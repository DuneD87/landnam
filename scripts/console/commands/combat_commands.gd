class_name CombatCommands
extends ConsoleCommandGroup

## Combate: estados, miembros cortados, sangre y lo que queda tirado por el suelo.

const CUT_USAGE := "cut [arm|forearm|thigh|shin] [left|right]"
## Por dónde corta cada parte: el miembro (BodyDamage) y si es por arriba (el brazo entero desde el
## hombro, la pierna desde el muslo) o por abajo (el antebrazo, la espinilla).
const CUT_PARTS := {"arm": ["arm", true], "forearm": ["arm", false], "thigh": ["leg", true],
	"shin": ["leg", false]}


func _register() -> void:
	_add("status", "status [<id> [left|right|zone] [seconds] | remove [id]]", "CON_HELP_STATUS",
		_cmd_status, 0, _complete_status, func() -> PackedStringArray: return StatusEffectData.ids())
	_add("sever", "sever [0-1|auto]", "CON_HELP_SEVER", _cmd_sever)
	_add("cut", CUT_USAGE, "CON_HELP_CUT", _cmd_cut, 0, _complete_cuts, _complete_cuts)
	_add("blood", "blood", "CON_HELP_BLOOD", _cmd_blood)
	_add("litter", "litter", "CON_HELP_LITTER", _cmd_litter)


func _cmd_status(args: PackedStringArray) -> String:
	var combat := _get_combat()
	if combat == null or combat.status == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	var status := combat.status
	var known := ", ".join(StatusEffectData.ids())
	if args.is_empty():
		if status.effects().is_empty():
			return paint(COLOR_OK, tr("CON_STATUS_NONE_AVAILABLE") % known)
		var lines := PackedStringArray()
		for effect in status.effects():
			lines.append(tr("CON_STATUS_LINE") % [effect.label(), ceili(effect.remaining), effect.severity])
		return paint(COLOR_OK, "\n".join(lines))
	if args[0].to_lower() == "remove":
		if args.size() < 2:
			status.restore()
			return paint(COLOR_OK, tr("CON_STATUS_NONE"))
		if not status.remove(StringName(args[1])):
			return paint(COLOR_ERR, tr("CON_STATUS_NOT_HAD") % args[1])
		return paint(COLOR_OK, tr("CON_STATUS_CURED") % args[1])
	var data := StatusEffectData.find(StringName(args[0]))
	if data == null:
		return paint(COLOR_ERR, tr("CON_STATUS_UNKNOWN") % known)
	var zone := &""
	var seconds := -1.0
	for arg in args.slice(1):
		if arg.is_valid_float():
			seconds = arg.to_float()
		elif arg.to_lower() == "left":
			zone = &"left_leg"
		elif arg.to_lower() == "right":
			zone = &"right_leg"
		elif BodyDamage.ZONES.has(StringName(arg)):
			zone = StringName(arg)
		else:
			return paint(COLOR_ERR, tr("CON_STATUS_UNKNOWN_ZONE") % [arg, ", ".join(PackedStringArray(BodyDamage.ZONES))])
	if data.per_zone and zone == &"":
		zone = [&"left_leg", &"right_leg"].pick_random()
	var effect := status.apply(data.id, zone, 0.5, seconds)
	if effect == null:
		return paint(COLOR_ERR, tr("CON_STATUS_FAILED"))
	return paint(COLOR_OK, "%s: %d s." % [effect.label(), ceili(effect.remaining)])


func _complete_status() -> PackedStringArray:
	var out := StatusEffectData.ids()
	out.append("remove")
	return out


func _cmd_sever(args: PackedStringArray) -> String:
	if not args.is_empty():
		if args[0].to_lower() == "auto":
			BodyDamage.sever_chance = -1.0
		elif args[0].is_valid_float():
			BodyDamage.sever_chance = clampf(args[0].to_float(), 0.0, 1.0)
		else:
			return _usage("sever [0-1|auto]")
	var chance := BodyDamage.sever_chance
	if chance < 0.0:
		return paint(COLOR_OK, tr("CON_SEVER_NATURAL"))
	return paint(COLOR_OK, tr("CON_SEVER_CHANCE") % roundi(chance * 100.0))


func _cmd_cut(args: PackedStringArray) -> String:
	var combat := _get_combat()
	if combat == null or combat.body_damage == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	var part: String = args[0].to_lower() if args.size() >= 1 else CUT_PARTS.keys().pick_random()
	if not CUT_PARTS.has(part):
		return paint(COLOR_ERR, tr("CON_CUT_UNKNOWN") % CUT_USAGE)
	var side: String = args[1].to_lower() if args.size() >= 2 else ["left", "right"].pick_random()
	var left := side != "right"
	var zone := StringName(("left_" if left else "right_") + String(CUT_PARTS[part][0]))
	if SettingsManager.gore_level() != SettingsManager.GORE_FULL:
		return paint(COLOR_ERR, tr("CON_CUT_GORE_OFF"))
	if not combat.body_damage.sever_zone(zone, CUT_PARTS[part][1]):
		return paint(COLOR_ERR, tr("CON_CUT_ALREADY"))
	return paint(COLOR_OK, tr("CON_CUT_DONE").format({"part": tr("CON_PART_" + part.to_upper()),
		"side": tr("CON_SIDE_LEFT" if left else "CON_SIDE_RIGHT")}))


func _complete_cuts() -> PackedStringArray:
	return PackedStringArray(CUT_PARTS.keys())


func _cmd_blood(_args: PackedStringArray) -> String:
	var player := _get_player() as Node3D
	if player == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	return paint(COLOR_OK, BloodPool.report(player.global_position))


func _cmd_litter(_args: PackedStringArray) -> String:
	var player := _get_player() as Node3D
	if player == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	return paint(COLOR_OK, GroundPickup.report(player))
