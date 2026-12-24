class_name HelpCommands
extends ConsoleCommandGroup

## La propia consola: la ayuda y limpiar la salida.


func _register() -> void:
	_add("help", "help [command]", "CON_HELP_HELP", _cmd_help)
	_add("clear", "clear", "CON_HELP_CLEAR", _cmd_clear)


func _cmd_help(args: PackedStringArray) -> String:
	if args.size() >= 1:
		var cmd: ConsoleCommand = console.find_command(args[0])
		if cmd == null:
			return paint(COLOR_ERR, tr("CON_NO_COMMAND") % args[0])
		return "%s\n  %s" % [paint(COLOR_INFO, cmd.usage), tr(cmd.description)]
	var names: PackedStringArray = console.command_names()
	names.sort()
	var out := paint(COLOR_INFO, tr("CON_COMMANDS")) + "\n"
	for n in names:
		var c: ConsoleCommand = console.find_command(n)
		out += "  %s — %s\n" % [paint(COLOR_OK, c.usage), tr(c.description)]
	return (out + paint(COLOR_MUTED, tr("CON_PATTERN_HELP"))).strip_edges()


func _cmd_clear(_args: PackedStringArray) -> String:
	console.clear()
	return ""
