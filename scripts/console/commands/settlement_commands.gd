class_name SettlementCommands
extends ConsoleCommandGroup

## Poblados, su gente y los colonos del jugador.


func _register() -> void:
	_add("village", "village [tp [granja|aldea|villa|castillo] | trust <0-100> | grudge <0-100> | quest <fetch|hunt|rescue|escort|errand|beast>]",
		"CON_HELP_VILLAGE", _cmd_village, 0, _words(["tp", "trust", "grudge"]))
	_add("settler", "settler [amount] [kit]", "CON_HELP_SETTLER", _cmd_settler, 0, _words(["kit"]))


## El poblado más cercano (Planet.get_settlements): cuál, a cuántos metros y en qué rumbo, o con "tp" el
## jugador de pie en su plaza.
func _cmd_village(args: PackedStringArray) -> String:
	var player := _get_player()
	var core := _get_core()
	if core == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	var field := core.get_settlements()
	if field.is_empty():
		return paint(COLOR_ERR, tr("CON_VILLAGE_NONE"))
	var up := _player_direction(core)
	var nearest := SettlementField.nearest(field, up)
	if args.size() > 1 and args[0] == "tp":
		# village tp <plantilla>: el más cercano de esa clase (granja, aldea, poblado, villa).
		nearest = -1
		var best := -INF
		for i in (field.villages as Array).size():
			var other: Dictionary = field.villages[i]
			if String(other.template) == args[1].to_lower() and (other.center as Vector3).dot(up) > best:
				best = (other.center as Vector3).dot(up)
				nearest = i
		if nearest < 0:
			return paint(COLOR_ERR, tr("CON_VILLAGE_NO_TEMPLATE") % args[1])
	var plan: Dictionary = field.villages[nearest]
	var center: Vector3 = plan.center
	if args.size() > 0 and args[0] == "tp":
		if not _stand_player_at(core, center):
			return paint(COLOR_ERR, tr("CON_TRAIL_TP_FAIL"))
		return paint(COLOR_OK, tr("CON_VILLAGE_TP_DONE"))
	var manager := (player.planet as Node).get_node_or_null(^"Settlements") as SettlementManager
	if args.size() > 1 and args[0] == "trust" and manager != null:
		var relations := manager.relations
		relations.add(nearest, clampf(float(args[1]), 0.0, SettlementRelations.MAX_TRUST) - relations.trust(nearest))
		return paint(COLOR_OK, tr("CON_VILLAGE_TRUST_DONE") % roundi(relations.trust(nearest)))
	if args.size() > 1 and args[0] == "grudge" and manager != null:
		# El rencor del poblado más cercano: desde 10 no hablan, desde 25 la guardia va a por el jugador.
		var relations := manager.relations
		relations.offend(nearest, clampf(float(args[1]), 0.0, SettlementRelations.GRUDGE_MAX) - relations.grudge(nearest), 0.0)
		return paint(COLOR_OK, tr("CON_VILLAGE_GRUDGE_DONE") % roundi(relations.grudge(nearest)))
	if args.size() > 1 and args[0] == "quest" and manager != null:
		return _village_quest(manager, nearest, player as Node3D, args[1].to_lower())
	var template := SettlementField.template(plan.template)
	var text := tr("CON_VILLAGE_NEAREST") % [
		tr(template.display_name) if template != null else str(plan.template), (plan.buildings as Array).size(),
		center.distance_to(up) * core.radius, _heading(up, center), (field.villages as Array).size()]
	if manager != null and manager.get_people() != null:
		var people := manager.get_people()
		text += " " + tr("CON_VILLAGE_PEOPLE") % [people.get_villagers().size(), people.pending()]
		# De qué se esconden, si se esconden: la fiera y a cuánto de la plaza.
		var village := people.village(nearest)
		if village != null and village.danger:
			var threat: NPCController = village.threat if is_instance_valid(village.threat) else null
			var away := (village.frame().affine_inverse() * threat.global_position).distance_to(village.center) \
				if threat != null else NAN
			text += "\n" + tr("CON_VILLAGE_DANGER") % [String(village.threat_kind),
				("%.0f m" % away) if is_finite(away) else "?"]
		if village != null:
			text += "\n" + _village_fight_report(village)
		# Los encargos abiertos, estén donde estén.
		for quest: Dictionary in manager.quests.open_list():
			text += "\n" + tr("CON_VILLAGE_QUEST") % [quest.name, quest.village_name, VillagerTalk.quest_status(quest,
				player.get("inventory") as Inventory)]
	return paint(COLOR_INFO, text)


## Cómo va la pelea en [village]: cuántos de sus aldeanos pelean, se esconden, están malheridos o a lo suyo,
## y la fiera de las que asustan (SettlementVillage.THREATS) más cercana a la plaza: su estado y a por quién va.
func _village_fight_report(village: SettlementVillage) -> String:
	var counts := [0, 0, 0, 0]
	for v in village.villagers:
		if not is_instance_valid(v):
			continue
		match v.act:
			Villager.Act.FIGHT:
				counts[0] += 1
			Villager.Act.HIDE:
				counts[1] += 1
			Villager.Act.DEAD:
				pass
			_:
				counts[3] += 1
	# Los muertos ya no están (se van al quedar sus restos): los cuenta el poblado (SettlementDeaths).
	var dead: Array = village.deaths.of_village(village.index) if village.deaths != null else [0, INF]
	counts[2] = dead[0]
	var text := tr("CON_VILLAGE_FIGHT") % counts
	if int(dead[0]) > 0:
		text += " " + tr("CON_VILLAGE_BACK") % (float(dead[1]) / 60.0)
	var to_local := village.frame().affine_inverse()
	var best: NPCController
	var best_d := INF
	for node in get_tree().get_nodes_in_group(AmbientAnimal.GROUP):
		var creature := node as NPCController
		if creature == null or creature.is_dead or creature.npc_type not in SettlementVillage.THREATS:
			continue
		var d := (to_local * creature.global_position).distance_to(village.center)
		if d < best_d:
			best = creature
			best_d = d
	if best == null:
		return text + "\n" + tr("CON_VILLAGE_NO_BEAST")
	var ai := best.ai_controller
	var target: Node3D = ai.target if ai != null and is_instance_valid(ai.target) else null
	return text + "\n" + tr("CON_VILLAGE_BEAST") % [String(best.npc_type), best_d,
		float(village.plan.get("extent", village.plaza_radius)) + SettlementVillage.DANGER_REACH,
		String(ai.get_current_state()) if ai != null else "?", "%s/%s" % [best.active, best.dormant],
		String(target.name) if target != null else "-"]


## El aldeano más cercano al jugador del poblado [v] pide ahora un encargo de [kind] (para probarlos).
func _village_quest(manager: SettlementManager, v: int, player: Node3D, kind: String) -> String:
	if not SettlementQuests.KINDS.has(kind):
		return paint(COLOR_ERR, tr("CON_VILLAGE_QUEST_KINDS") % ", ".join(SettlementQuests.KINDS.keys()))
	var village := manager.village_of(v)
	var best: Villager
	if village != null:
		for villager in village.villagers:
			if is_instance_valid(villager) and (best == null or villager.global_position.distance_to(player.global_position)
					< best.global_position.distance_to(player.global_position)):
				best = villager
	if best == null:
		return paint(COLOR_ERR, tr("CON_VILLAGE_QUEST_NOBODY"))
	var quest := manager.quests.force_offer(best.resident, v, village.name, village.prey_near(SettlementQuests.SCOUT_REACH), kind)
	if quest.is_empty():
		return paint(COLOR_ERR, tr("CON_VILLAGE_QUEST_NOBODY"))
	return paint(COLOR_OK, tr("CON_VILLAGE_QUEST_FORCED") % [best.resident.get("name", ""),
		VillagerTalk.quest_status(quest, player.get("inventory") as Inventory)])


## Colonos de prueba: vecinos de los poblados más cercanos que se quedan a vivir donde está el jugador
## (SettlementCompanions.spawn_settlers); con kit, con las herramientas de todos los oficios.
func _cmd_settler(args: PackedStringArray) -> String:
	var player := _get_player() as Node3D
	var companions := get_tree().get_first_node_in_group(SettlementCompanions.GROUP) as SettlementCompanions
	if player == null or companions == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	var amount := 1
	var kit := false
	for arg in args:
		if arg == "kit":
			kit = true
		elif arg.is_valid_int() and int(arg) > 0:
			amount = int(arg)
		else:
			return _usage("settler [amount] [kit]")
	var made := companions.spawn_settlers(amount, player.global_position, kit)
	if made.is_empty():
		return paint(COLOR_ERR, tr("CON_SETTLER_NONE") % SettlementCompanions.MAX_SETTLERS)
	return paint(COLOR_OK, tr("CON_SETTLER_DONE") % [made.size(), companions.settler_count(),
		SettlementCompanions.MAX_SETTLERS])
