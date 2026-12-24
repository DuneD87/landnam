class_name CreatureCommands
extends ConsoleCommandGroup

## Animales y fauna: soltarlos, ver qué hacen y por qué aparecen o no.

## Lo que suelta `spawn`: animales y, al final, monstruos (trasgos, ogros, espectros...). Los monstruos
## no reciben hunt(): como los animales, van a por el jugador cuando lo perciben.
const SPAWN_SCENES := {
	"bear": "res://scenes/animals/Bear.tscn",
	"deer": "res://scenes/animals/Deer.tscn",
	"lion": "res://scenes/animals/Lion.tscn",
	"buffalo": "res://scenes/animals/Buffalo.tscn",
	"wolf": "res://scenes/animals/Wolf.tscn",
	"hind": "res://scenes/animals/Hind.tscn",
	"boar": "res://scenes/animals/Boar.tscn",
	"moose": "res://scenes/animals/Moose.tscn",
	"lynx": "res://scenes/animals/Lynx.tscn",
	"mountain_goat": "res://scenes/animals/MountainGoat.tscn",
	"bighorn": "res://scenes/animals/Bighorn.tscn",
	"puma": "res://scenes/animals/Puma.tscn",
	"lioness": "res://scenes/animals/Lioness.tscn",
	"wildebeest": "res://scenes/animals/Wildebeest.tscn",
	"pronghorn": "res://scenes/animals/Pronghorn.tscn",
	"hyena": "res://scenes/animals/Hyena.tscn",
	"alligator": "res://scenes/animals/Alligator.tscn",
	"donkey": "res://scenes/animals/Donkey.tscn",
	"horse": "res://scenes/animals/Horse.tscn",
	"rhinoceros": "res://scenes/animals/Rhinoceros.tscn",
	"elephant": "res://scenes/animals/Elephant.tscn",
	"mammoth": "res://scenes/animals/Mammoth.tscn",
	"cow": "res://scenes/animals/Cow.tscn",
	"calf": "res://scenes/animals/Calf.tscn",
	"goat": "res://scenes/animals/Goat.tscn",
	"labrador": "res://scenes/animals/Labrador.tscn",
	"bloodhound": "res://scenes/animals/Bloodhound.tscn",
	# Monstruos.
	"goblin": "res://scenes/monsters/Goblin.tscn",
	"ogre": "res://scenes/monsters/Ogre.tscn",
	"wraith": "res://scenes/monsters/Wraith.tscn",
	# El jefe de las cuevas suelto a mano: CaveGuardian no lo sigue, matarlo no rompe los sellos.
	"obsidian_terror": "res://scenes/monsters/ObsidianTerror.tscn",
	# El esbirro de Cthulhu: en el agua nada (en el mar puesto a la distancia, cae al fondo y sube).
	"minion": "res://scenes/monsters/Minion.tscn",
}


func _register() -> void:
	_add("spawn", "spawn <creature> [amount] [distance] [variant]", "CON_HELP_SPAWN",
		_cmd_spawn, 1, _complete_animals, _complete_animals)
	_add("ai", "ai [radius]", "CON_HELP_AI", _cmd_ai)
	_add("notarget", "notarget [on|off]", "CON_HELP_NOTARGET", _cmd_notarget)
	_add("fauna", "fauna [on|off] [aves|tierra|agua]", "CON_HELP_FAUNA",
		_cmd_fauna, 0, _words(["on", "off", "aves", "tierra", "agua"]))


## Suelta animales o monstruos sobre el terreno delante del jugador, repartidos en abanico. Quedan fuera del
## pool de fauna (no se reciclan por distancia) y su cadáver dura dos minutos para despellejarlo.
## Salen como una manada (join_group); una palabra que no sea número es la variante para todos.
func _cmd_spawn(args: PackedStringArray) -> String:
	var player := _get_planet_player()
	if player == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER_PLANET"))
	var kind := args[0].to_lower()
	if not SPAWN_SCENES.has(kind):
		return paint(COLOR_ERR, tr("CON_UNKNOWN_ANIMAL") % [kind, ", ".join(SPAWN_SCENES.keys())])
	var numbers: Array[String] = []
	var variant_id := ""
	for arg in args.slice(1):
		if arg.is_valid_float():
			numbers.append(arg)
		else:
			variant_id = arg.to_lower()
	var count := clampi(numbers[0].to_int(), 1, 12) if numbers.size() >= 1 and numbers[0].is_valid_int() else 1
	var distance := clampf(numbers[1].to_float(), 3.0, 80.0) if numbers.size() >= 2 else 14.0
	var scene: PackedScene = load(SPAWN_SCENES[kind])
	var up := -player.gravity_direction.normalized()
	var forward := _facing(player, up)
	var side := up.cross(forward)
	var space := player.get_world_3d().direct_space_state
	var placed := 0
	var leader: NPCController = null
	for i in count:
		var spread := (float(i) - (count - 1) * 0.5) * 4.0
		var guess := player.global_position + forward * distance + side * spread
		var query := PhysicsRayQueryParameters3D.create(guess + up * 40.0, guess - up * 60.0)
		query.collision_mask = 1
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var animal := scene.instantiate() as NPCController
		get_tree().current_scene.add_child(animal)
		_place_creature(animal, player, hit.position + up * 1.2)
		if leader == null:
			leader = animal
		else:
			animal.join_group(leader)
		if variant_id != "":
			var known: Array[String] = []
			for v in animal.variants:
				known.append(String(v.id))
				if String(v.id) == variant_id:
					animal.apply_variant(v, randf_range(v.size.x, v.size.y))
			if not variant_id in known:
				animal.queue_free()
				return paint(COLOR_ERR, tr("CON_NO_VARIANT") % [kind, variant_id,
					", ".join(known) if not known.is_empty() else tr("CON_NONE")])
		placed += 1
	return paint(COLOR_OK, tr("CON_SPAWNED") % [placed, kind + (" " + variant_id if variant_id != "" else ""),
		distance])


func _complete_animals() -> PackedStringArray:
	return PackedStringArray(SPAWN_SCENES.keys())


func _cmd_ai(args: PackedStringArray) -> String:
	var player := _get_player() as Node3D
	if player == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	var radius := clampf(args[0].to_float(), 5.0, 500.0) if args.size() >= 1 and args[0].is_valid_float() else 80.0
	var found: Array = []
	for node in get_tree().get_nodes_in_group("npc"):
		var npc := node as NPCController
		if npc == null or not npc.active:
			continue
		var dist := npc.global_position.distance_to(player.global_position)
		if dist <= radius:
			found.append([dist, npc])
	if found.is_empty():
		return paint(COLOR_MUTED, tr("CON_AI_NONE") % radius)
	found.sort_custom(func(a, b): return a[0] < b[0])
	var lines: Array[String] = []
	for entry in found:
		var npc: NPCController = entry[1]
		var ai := npc.ai_controller
		var line := "[color=%s]%s[/color] %.0f m  %s" % [COLOR_INFO, ("%s %s" % [npc.npc_type, npc.describe_variant()]).strip_edges(),
			entry[0], ai.get_current_state()]
		var state := ai.get_node_or_null(NodePath(ai.get_current_state()))
		if state != null and state.has_method(&"debug_line"):
			line += "  " + state.debug_line()
		if npc.wounds != null and npc.is_wounded():
			var health := npc.health_component
			line += "  " + tr("CON_AI_WOUNDS") % [health.health, health.max_health, npc.wounds.bleed_rate(),
				npc.wounds.pace(), npc.wounds.drops]
		lines.append(line)
	return "\n".join(lines)


## Las criaturas ignoran al jugador (para mirar peleas con compañeros y aldeanos). Al activarlo, las
## que ya iban a por él lo sueltan.
func _cmd_notarget(args: PackedStringArray) -> String:
	AIController.ignore_player = _switch(args, AIController.ignore_player)
	if AIController.ignore_player:
		for node in get_tree().get_nodes_in_group(&"npc"):
			var npc := node as NPCController
			if npc == null or npc.ai_controller == null:
				continue
			var target := npc.ai_controller.target
			if target != null and target.is_in_group(&"player"):
				npc.ai_controller.target = null
				if npc.perception != null:
					npc.perception.forget()
	return paint(COLOR_OK, tr("CON_NOTARGET") % _on_off(AIController.ignore_player))


## Por qué una especie no aparece: cuántos hay vivos, cuántos caben y en qué filtro se cae cada
## candidato. Sin esto, un spawn que no cuaja solo se puede diagnosticar dando vueltas por el mapa.
func _cmd_fauna(args: PackedStringArray) -> String:
	var spawners := get_tree().get_nodes_in_group(AmbientFaunaSpawner.GROUP)
	if spawners.is_empty():
		return paint(COLOR_ERR, tr("CON_NO_SPAWNERS"))
	if not args.is_empty() and args[0].to_lower() in ["on", "off"]:
		return _toggle_fauna(spawners, args[0].to_lower() == "on", args[1].to_lower() if args.size() > 1 else "")
	var lines: Array[String] = []
	for node in spawners:
		var spawner := node as AmbientFaunaSpawner
		if spawner == null or spawner.profile == null:
			continue
		var alive := 0
		for animal in spawner._pool:
			if animal.active:
				alive += 1
		var activity := spawner.activity()
		lines.append("%s  %s" % [paint(COLOR_INFO, spawner.name), tr("CON_FAUNA_LINE") % [alive,
			mini(spawner.target_population(), roundi(spawner.target_population() * activity)),
			roundi(activity * 100.0), spawner._pool.size(), spawner.profile.spawn_radius]])
		var ground := spawner.habitat as GroundFaunaHabitat
		if ground == null:
			continue
		lines.append("[color=%s]   %s[/color]" % [COLOR_MUTED, ground.report()])
	return "\n".join(lines)


## Apaga (o enciende) en caliente los spawners de un grupo, para ver lo que cuesta: apagado, cada
## criatura sale del juego (oculta, sin física ni proceso) y el spawner deja de reponerlas. Grupos:
## aves (pájaros, gaviotas, patos), tierra (NPC y fauna pequeña), agua (peces y fauna marina);
## sin grupo, todos.
func _toggle_fauna(spawners: Array, on: bool, group: String) -> String:
	if not (group in ["", "aves", "tierra", "agua"]):
		return paint(COLOR_ERR, tr("CON_FAUNA_BAD_GROUP") % group)
	var touched := 0
	for node in spawners:
		var spawner := node as AmbientFaunaSpawner
		if spawner == null or spawner.profile == null:
			continue
		var kind := "tierra" if spawner.profile is GroundFaunaProfile \
			else ("aves" if spawner.profile is AmbientBirdProfile else "agua")
		if group != "" and kind != group:
			continue
		if not on:
			for animal in spawner._pool:
				if animal.in_play():
					animal.deactivate()
		spawner.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
		touched += 1
	var what := group if group != "" else tr("CON_FAUNA_ALL")
	return paint(COLOR_OK if on else COLOR_MUTED, tr("CON_FAUNA_ON" if on else "CON_FAUNA_OFF") % [what, touched])
