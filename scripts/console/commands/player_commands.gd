class_name PlayerCommands
extends ConsoleCommandGroup

## El jugador: aspecto, inventario, vida, necesidades y experiencia.

const XP_USAGE := "xp [add <n> | level <n> | attr <name> <n> | respec]"
var _character_editor: CharacterCreationScreen
var _editor_player: Node
var _editor_input_enabled := false
var _editor_mouse_mode := Input.MOUSE_MODE_CAPTURED


func _register() -> void:
	_add("character", "character", "CON_HELP_CHARACTER", _cmd_character)
	_add("give", "give <item_id> [amount]", "CON_HELP_GIVE", _cmd_give, 1, _complete_item_ids, _complete_item_ids)
	_add("items", "items [filter]", "CON_HELP_ITEMS", _cmd_items)
	_add("heal", "heal [amount]", "CON_HELP_HEAL", _cmd_heal)
	_add("god", "god [on|off]", "CON_HELP_GOD", _cmd_god)
	_add("die", "die", "CON_HELP_DIE", _cmd_die)
	_add("needs", "needs [<name> <value> | fill | empty | pause [on|off] | rate <x>]", "CON_HELP_NEEDS",
		_cmd_needs, 0, _complete_needs)
	_add("xp", XP_USAGE, "CON_HELP_XP", _cmd_xp, 0, _complete_xp)


func blocks_console() -> bool:
	return is_instance_valid(_character_editor)


## El editor del personaje, sobre una copia: lo aplicado se guarda con la partida.
func _cmd_character(args: PackedStringArray) -> String:
	if not args.is_empty():
		return _usage("character")
	var player := _get_player()
	if GameManager.current_state != GameManager.State.PLAYING or get_tree().paused \
			or not is_instance_valid(player) or player.get("appearance_rig") == null:
		return paint(COLOR_ERR, tr("CON_CHARACTER_NEEDS_GAME"))
	if console.is_open():
		console.close()
	_editor_player = player
	_editor_input_enabled = player.input_enabled
	_editor_mouse_mode = Input.get_mouse_mode()
	_character_editor = CharacterCreationScreen.new()
	_character_editor.editing = true
	_character_editor.process_mode = Node.PROCESS_MODE_ALWAYS
	if GameManager.character != null:
		_character_editor.character = CharacterData.from_dict(GameManager.character.to_dict())
	_character_editor.finished.connect(_apply_character_edit)
	_character_editor.cancelled.connect(_character_editor.queue_free)
	_character_editor.tree_exiting.connect(_resume_after_character_edit)
	player.input_enabled = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_tree().paused = true
	get_tree().root.add_child(_character_editor)
	return ""


func _apply_character_edit(character: CharacterData) -> void:
	if is_instance_valid(_editor_player) and _editor_player == _get_player():
		GameManager.character = character
		var rig: CharacterAppearanceRig = _editor_player.appearance_rig
		rig.apply(character.appearance)
		var equipment: CharacterWindow = _editor_player.get("character_window")
		if equipment != null:
			equipment.refresh()
		_print(paint(COLOR_INFO, tr("CON_CHARACTER_APPLIED")))
	_character_editor.queue_free()


func _resume_after_character_edit() -> void:
	if is_instance_valid(_editor_player):
		_editor_player.input_enabled = _editor_input_enabled
	_editor_player = null
	_character_editor = null
	Input.set_mouse_mode(_editor_mouse_mode)
	get_tree().paused = false


func _cmd_give(args: PackedStringArray) -> String:
	var player := _get_player()
	if player == null or player.get("inventory") == null:
		return paint(COLOR_ERR, tr("CON_NO_INVENTORY"))
	var id := StringName(args[0])
	var item_data: ItemData = ItemCatalog.get_item(id)
	if item_data == null:
		return paint(COLOR_ERR, tr("CON_UNKNOWN_ITEM") % args[0])
	var amount := 1
	if args.size() >= 2 and args[1].is_valid_int():
		amount = maxi(1, args[1].to_int())
	var excess: int = player.inventory.add_item(item_data, amount)
	var added := amount - excess
	if excess > 0:
		return paint(COLOR_OK, tr("CON_ADDED_FULL") % [args[0], added, excess])
	return paint(COLOR_OK, tr("CON_ADDED") % [args[0], added])


func _cmd_items(args: PackedStringArray) -> String:
	ItemCatalog.get_item(&"")
	var filter := args[0].to_lower() if args.size() >= 1 else ""
	var ids := ItemCatalog.items.keys().map(func(k): return str(k))
	if filter != "":
		if ConsolePattern.is_pattern(filter):
			var found: Variant = ConsolePattern.matches(filter, PackedStringArray(ids))
			if found == null:
				return paint(COLOR_ERR, tr("CON_PATTERN_BAD_REGEX") % filter)
			ids = found
		else:
			ids = ids.filter(func(s): return filter in s.to_lower())
	ids.sort()
	if ids.is_empty():
		return paint(COLOR_MUTED, tr("CON_NO_MATCHES"))
	return paint(COLOR_INFO, tr("CON_ITEMS_COUNT") % ids.size()) + "\n" + " ".join(ids)


func _complete_item_ids() -> PackedStringArray:
	ItemCatalog.get_item(&"")
	var ids := PackedStringArray()
	for k in ItemCatalog.items.keys():
		ids.append(str(k))
	return ids


func _cmd_heal(args: PackedStringArray) -> String:
	var hc := _get_health()
	if hc == null:
		return paint(COLOR_ERR, tr("CON_NO_HEALTH"))
	var amount: float = hc.max_health
	if args.size() >= 1 and args[0].is_valid_float():
		amount = args[0].to_float()
	hc.heal(amount)
	var combat := _get_combat()
	if args.is_empty() and combat != null and combat.body_damage != null:
		combat.body_damage.restore()
		combat.status.restore()
	return paint(COLOR_OK, tr("CON_HEALED") % [str(amount), str(hc.health), str(hc.max_health)])


func _cmd_god(args: PackedStringArray) -> String:
	var hc := _get_health()
	if hc == null:
		return paint(COLOR_ERR, tr("CON_NO_HEALTH"))
	hc.invincible = _switch(args, hc.invincible)
	return paint(COLOR_OK, tr("CON_GOD") % _on_off(hc.invincible))


func _cmd_die(_args: PackedStringArray) -> String:
	var hc := _get_health() as HealthComponent
	if hc == null:
		return paint(COLOR_ERR, tr("CON_NO_HEALTH"))
	hc.invincible = false
	hc.take_damage(hc.health + 1.0)
	return paint(COLOR_OK, tr("CON_DIED"))


func _cmd_needs(args: PackedStringArray) -> String:
	var player := _get_player()
	var needs: SurvivalNeeds = player.get("needs") if player != null else null
	if needs == null:
		return paint(COLOR_ERR, tr("CON_NO_NEEDS"))
	if args.is_empty():
		var lines := PackedStringArray()
		for need in SurvivalNeeds.NAMES:
			lines.append("  %s: %.2f" % [need, needs.get_value(need)])
		var title := tr("CON_NEEDS_TITLE_PAUSED" if needs.paused else "CON_NEEDS_TITLE") % str(needs.rate)
		return "%s\n%s\n  %s\n  %s" % [paint(COLOR_INFO, title), "\n".join(lines),
			tr("CON_NEEDS_FELT") % [needs.felt_temperature, needs.temperature_word(),
				roundi(needs.shelter * 100.0), tr("UI_YES" if needs.submerged else "UI_NO")],
			tr("CON_NEEDS_WATER") % [needs.water, needs.water_capacity(), _water_word(player)]]
	var sub := args[0].to_lower()
	match sub:
		"fill":
			needs.refill()
			return paint(COLOR_OK, tr("CON_NEEDS_FILLED"))
		"empty":
			for need in ["hunger", "thirst", "rest", "sanity", "oxygen"]:
				needs.set_value(need, 0.0)
			return paint(COLOR_OK, tr("CON_NEEDS_EMPTIED"))
		"pause":
			needs.paused = _is_on(args[1]) if args.size() >= 2 else not needs.paused
			return paint(COLOR_OK, tr("CON_NEEDS_PAUSED" if needs.paused else "CON_NEEDS_RUNNING"))
		"rate":
			if args.size() < 2 or not args[1].is_valid_float():
				return paint(COLOR_ERR, tr("CON_NEEDS_RATE_USAGE"))
			needs.rate = maxf(args[1].to_float(), 0.0)
			return paint(COLOR_OK, tr("CON_NEEDS_RATE") % str(needs.rate))
	var need := sub
	if not SurvivalNeeds.NAMES.has(need):
		return paint(COLOR_ERR, tr("CON_UNKNOWN_NEED") % [args[0], ", ".join(SurvivalNeeds.NAMES)])
	if args.size() < 2 or not args[1].is_valid_float():
		return paint(COLOR_INFO, "%s: %.2f" % [need, needs.get_value(need)])
	needs.set_value(need, args[1].to_float())
	return paint(COLOR_OK, "%s → %.2f." % [need, needs.get_value(need)])


func _water_word(player: Node) -> String:
	var survival: SurvivalActions = player.get("survival")
	if survival == null:
		return "?"
	match survival.water_here():
		&"fresh":
			return tr("CON_WATER_FRESH")
		&"salt":
			return tr("CON_WATER_SALT")
	return tr("CON_WATER_NONE")


func _complete_needs() -> PackedStringArray:
	var options := PackedStringArray(SurvivalNeeds.NAMES)
	options.append_array(["fill", "empty", "pause", "rate"])
	return options


func _cmd_xp(args: PackedStringArray) -> String:
	var progression := Progression.of(_get_player())
	if progression == null:
		return paint(COLOR_ERR, tr("CON_NO_PROGRESSION"))
	if args.is_empty():
		var lines := PackedStringArray()
		for attribute in Progression.ATTRIBUTES:
			lines.append("  %s: %d" % [attribute, progression.get_attribute(attribute)])
		return "%s\n%s" % [paint(COLOR_INFO, tr("CON_XP_TITLE") % [progression.level, progression.xp,
			progression.xp_to_next(), progression.points]), "\n".join(lines)]
	match args[0].to_lower():
		"add":
			if args.size() < 2 or not args[1].is_valid_float():
				return paint(COLOR_ERR, XP_USAGE)
			progression.recover(args[1].to_float())
		"level":
			if args.size() < 2 or not args[1].is_valid_int():
				return paint(COLOR_ERR, XP_USAGE)
			progression.set_level(args[1].to_int())
		"attr":
			if args.size() < 3 or not args[2].is_valid_int():
				return paint(COLOR_ERR, XP_USAGE)
			if not Progression.ATTRIBUTES.has(StringName(args[1].to_lower())):
				return paint(COLOR_ERR, tr("CON_UNKNOWN_ATTRIBUTE") % [args[1],
					", ".join(PackedStringArray(Progression.ATTRIBUTES))])
			progression.set_attribute(StringName(args[1].to_lower()), args[2].to_int())
		"respec":
			progression.respec()
		_:
			return paint(COLOR_ERR, XP_USAGE)
	return paint(COLOR_OK, tr("CON_XP_TITLE") % [progression.level, progression.xp, progression.xp_to_next(),
		progression.points])


func _complete_xp() -> PackedStringArray:
	var options := PackedStringArray(["add", "level", "attr", "respec"])
	for attribute in Progression.ATTRIBUTES:
		options.append(String(attribute))
	return options
