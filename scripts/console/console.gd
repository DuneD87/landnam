extends CanvasLayer

## Consola de depuración (autoload): una capa con salida y entrada, abrible con "toggle_console".
## Los comandos son ConsoleCommand autodescriptivos en un registro, así /help y el autocompletado se
## generan solos. Resuelve sus objetivos de forma perezosa (jugador, clima, sol) sin acoplarse.
## Los comandos y sus argumentos son en inglés en todos los idiomas; su ayuda (claves CON_HELP_*) y
## lo que contestan (CON_*) salen de localization/translations.csv.

const COLOR_OK := "#7CFC9A"
const COLOR_ERR := "#FF6B6B"
const COLOR_INFO := "#9AD1FF"
const COLOR_MUTED := "#9aa0a6"
const MAX_HISTORY := 50
## Tope de ejecuciones al desplegar un patrón con Enter (que `give *` no entierre al jugador).
const MAX_EXPANSION := 64
## Palabras de `toon` y el global uniform de toon_light.gdshaderinc que ajusta cada una.
const TOON_KEYS := {"threshold": &"toon_threshold", "softness": &"toon_softness", "gradient": &"toon_gradient"}
## Alias del prototipo para conservar los comandos ya usados; la ayuda y Tab usan inglés.
const TOON_ALIASES := {"umbral": "threshold", "suave": "softness", "degradado": "gradient"}
const TOON_USAGE := "toon [on|off|<0-1>] [threshold <x>] [softness <x>] [gradient <0-1>]"

var _commands: Dictionary = {}          # name:String -> ConsoleCommand
var _history: Array[String] = []        # comandos introducidos (para ↑/↓)
var _history_index: int = -1

var _output: RichTextLabel
var _input_field: LineEdit
var _is_open: bool = false
var _grid_inspector: GridInspector

var _prev_mouse_mode := Input.MOUSE_MODE_CAPTURED
var _prev_input_enabled: bool = false
var _character_editor: CharacterCreationScreen
var _editor_player: Node
var _editor_input_enabled := false
var _editor_mouse_mode := Input.MOUSE_MODE_CAPTURED
## Valores de la luz por bandas tal como se subieron (global uniform -> float); vacío hasta el
## primer `toon`, que parte de los de project.godot.
var _toon: Dictionary = {}


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_register_commands()
	# Diferido: el autoload Settings, que pone el idioma elegido, arranca después que este.
	(func() -> void: _print(_paint(COLOR_MUTED, tr("CON_READY")))).call_deferred()
	_set_visible(false)



func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	panel.offset_bottom = 360
	panel.self_modulate = Color(1, 1, 1, 0.92)
	root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	_output = RichTextLabel.new()
	_output.bbcode_enabled = true
	_output.scroll_following = true
	_output.selection_enabled = true
	_output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_output.custom_minimum_size = Vector2(0, 312)
	_output.add_theme_font_size_override("normal_font_size", 24)
	vbox.add_child(_output)

	_input_field = LineEdit.new()
	_input_field.placeholder_text = "CON_PLACEHOLDER"
	_input_field.clear_button_enabled = true
	_input_field.context_menu_enabled = false
	_input_field.gui_input.connect(_on_input_field_gui_input)
	_input_field.add_theme_font_size_override("font_size", 24)
	vbox.add_child(_input_field)



func _input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_console"):
		if is_instance_valid(_character_editor):
			get_viewport().set_input_as_handled()
			return
		toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	_set_visible(not _is_open)


func _set_visible(open: bool) -> void:
	_is_open = open
	visible = open
	if open:
		_prev_mouse_mode = Input.get_mouse_mode()
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		var player := _get_player()
		if player != null:
			_prev_input_enabled = player.input_enabled
			player.input_enabled = false
		_input_field.clear()
		_input_field.grab_focus()
		_history_index = _history.size()
	else:
		Input.set_mouse_mode(_prev_mouse_mode)
		var player := _get_player()
		if player != null:
			player.input_enabled = _prev_input_enabled


func _on_input_field_gui_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed):
		return
	match event.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			_submit()
			_input_field.accept_event()
		KEY_UP:
			_navigate_history(-1)
			_input_field.accept_event()
		KEY_DOWN:
			_navigate_history(1)
			_input_field.accept_event()
		KEY_TAB:
			_autocomplete()
			_input_field.accept_event()


func _navigate_history(dir: int) -> void:
	if _history.is_empty():
		return
	_history_index = clampi(_history_index + dir, 0, _history.size())
	if _history_index >= _history.size():
		_input_field.text = ""
	else:
		_input_field.text = _history[_history_index]
	_input_field.caret_column = _input_field.text.length()



func _submit() -> void:
	var line := _input_field.text.strip_edges()
	_input_field.clear()
	if line.is_empty():
		return

	if _history.is_empty() or _history.back() != line:
		_history.append(line)
		if _history.size() > MAX_HISTORY:
			_history.pop_front()
	_history_index = _history.size()

	_print("[color=%s]> %s[/color]" % [COLOR_MUTED, line])
	_run(line)


func _run(line: String) -> void:
	var parts := _tokenize(line)
	if parts.is_empty():
		return
	var cmd_name := parts[0].to_lower()
	var args := parts.slice(1)

	var cmd: ConsoleCommand = _commands.get(cmd_name)
	if cmd == null:
		_err(tr("CON_UNKNOWN_COMMAND") % cmd_name)
		return
	if args.size() < cmd.min_args:
		_err(tr("CON_USAGE") % cmd.usage)
		return
	if cmd.expander.is_valid():
		for i in args.size():
			if _is_pattern(args[i]):
				_run_expanded(cmd, args, i)
				return

	var result: Variant = cmd.callable.call(PackedStringArray(args))
	if result is String and not result.is_empty():
		_print(result)


## Tokeniza respetando comillas dobles (para nombres con espacios).
func _tokenize(line: String) -> PackedStringArray:
	var tokens := PackedStringArray()
	var current := ""
	var in_quotes := false
	for c in line:
		if c == '"':
			in_quotes = not in_quotes
		elif c == ' ' and not in_quotes:
			if current != "":
				tokens.append(current)
				current = ""
		else:
			current += c
	if current != "":
		tokens.append(current)
	return tokens


## Ejecuta [cmd] una vez por cada opción de su expander que case con el patrón de args[index].
func _run_expanded(cmd: ConsoleCommand, args: PackedStringArray, index: int) -> void:
	var pattern := args[index]
	var matches: Variant = _match_pattern(pattern, cmd.expander.call())
	if matches == null:
		_err(tr("CON_PATTERN_BAD_REGEX") % pattern)
		return
	if matches.is_empty():
		_err(tr("CON_PATTERN_NONE") % pattern)
		return
	if matches.size() > MAX_EXPANSION:
		_err(tr("CON_PATTERN_TOO_MANY") % [pattern, matches.size(), MAX_EXPANSION])
		return
	_info(tr("CON_PATTERN_RUN") % [pattern, matches.size()])
	for m: String in matches:
		var each := args.duplicate()
		each[index] = m
		var result: Variant = cmd.callable.call(each)
		if result is String and not result.is_empty():
			_print(result)


## Un argumento con * o ? es un patrón glob; entre barras (/^bear_(head|paw)/), una regex.
func _is_pattern(token: String) -> bool:
	return "*" in token or "?" in token or _is_regex(token)


func _is_regex(token: String) -> bool:
	return token.length() >= 2 and token.begins_with("/") and token.ends_with("/")


## Las [options] que casan con [pattern] (sin distinguir mayúsculas), ordenadas; null si la regex
## no compila. El glob casa la palabra entera; la regex, en cualquier parte (anclar con ^ y $).
func _match_pattern(pattern: String, options: PackedStringArray) -> Variant:
	var out: Array = []
	if _is_regex(pattern):
		var re := RegEx.new()
		if re.compile("(?i)" + pattern.substr(1, pattern.length() - 2)) != OK:
			return null
		for o in options:
			if re.search(o) != null:
				out.append(o)
	else:
		for o in options:
			if o.matchn(pattern):
				out.append(o)
	out.sort()
	return out


## Tab: completa la última palabra (comando o argumento). Con varias opciones avanza hasta su prefijo
## común y las lista; con un patrón (bear_*, /regex/) lista las que casan sin tocar la línea, para que
## Enter las aplique todas en los comandos que lo admiten.
func _autocomplete() -> void:
	var line := _input_field.text
	var parts := _tokenize(line)
	var prefix := ""
	var options := PackedStringArray()
	var cmd: ConsoleCommand = null
	if parts.size() <= 1 and not line.ends_with(" "):
		prefix = "" if parts.is_empty() else parts[0]
		options = PackedStringArray(_commands.keys())
	else:
		cmd = _commands.get(parts[0].to_lower())
		if cmd == null or not cmd.completer.is_valid():
			return
		prefix = "" if line.ends_with(" ") else parts[parts.size() - 1]
		options = cmd.completer.call()
	var head := line.substr(0, line.rfind(prefix)) if prefix != "" else line

	if _is_pattern(prefix):
		var found: Variant = _match_pattern(prefix, options)
		if found == null:
			_err(tr("CON_PATTERN_BAD_REGEX") % prefix)
		elif found.is_empty():
			_print(_paint(COLOR_MUTED, tr("CON_NO_MATCHES")))
		elif found.size() == 1:
			_set_line(head + str(found[0]) + " ")
		else:
			var key := "CON_PATTERN_LIST_ENTER" if cmd != null and cmd.expander.is_valid() else "CON_PATTERN_LIST"
			_print(_paint(COLOR_INFO, tr(key) % found.size()) + " " + _paint(COLOR_MUTED, " ".join(found)))
		return

	var matches := Array(options).filter(func(o: String) -> bool: return o.begins_with(prefix))
	matches.sort()
	if matches.is_empty():
		return
	if matches.size() == 1:
		_set_line(head + str(matches[0]) + " ")
		return
	var common := _common_prefix(matches)
	if common.length() > prefix.length():
		_set_line(head + common)
	_print(_paint(COLOR_MUTED, "(%d) %s" % [matches.size(), " ".join(matches)]))


func _set_line(text: String) -> void:
	_input_field.text = text
	_input_field.caret_column = text.length()


static func _common_prefix(words: Array) -> String:
	var common: String = words[0]
	for w: String in words:
		while not w.begins_with(common):
			common = common.left(-1)
	return common



func _print(msg: String) -> void:
	_output.append_text(msg + "\n")

func _err(msg: String) -> void:
	_print("[color=%s]%s[/color]" % [COLOR_ERR, msg])

func _info(msg: String) -> void:
	_print("[color=%s]%s[/color]" % [COLOR_INFO, msg])


## [text] (ya traducido) en [color], para devolverlo como respuesta.
func _paint(color: String, text: String) -> String:
	return "[color=%s]%s[/color]" % [color, text]



func _get_player() -> Node:
	return GameManager.player

func _get_weather() -> Node:
	return get_tree().get_first_node_in_group("weather")

func _get_sun() -> Node:
	return get_tree().get_first_node_in_group("sun_controller")



func _add(cmd: ConsoleCommand) -> void:
	_commands[cmd.name] = cmd

## Cada comando con su sintaxis (en inglés, como el comando) y la clave de su ayuda.
func _register_commands() -> void:
	_add(ConsoleCommand.new("help", "help [command]", "CON_HELP_HELP", _cmd_help))
	_add(ConsoleCommand.new("clear", "clear", "CON_HELP_CLEAR", _cmd_clear))
	_add(ConsoleCommand.new("character", "character", "CON_HELP_CHARACTER", _cmd_character))
	_add(ConsoleCommand.new("give", "give <item_id> [amount]", "CON_HELP_GIVE", _cmd_give, 1, _complete_item_ids,
		_complete_item_ids))
	_add(ConsoleCommand.new("items", "items [filter]", "CON_HELP_ITEMS", _cmd_items))
	_add(ConsoleCommand.new("weather", "weather <event|reset|list>", "CON_HELP_WEATHER", _cmd_weather, 1,
		_complete_weather))
	_add(ConsoleCommand.new("snow", "snow [fresh <0-1> | body <0-1>]", "CON_HELP_SNOW", _cmd_snow, 0,
		func() -> PackedStringArray: return PackedStringArray(["fresh", "body"])))
	_add(ConsoleCommand.new("tp", "tp <x> <y> <z>", "CON_HELP_TP", _cmd_tp, 3))
	_add(ConsoleCommand.new("fasttravel", "fasttravel [on|off]", "CON_HELP_FASTTRAVEL", _cmd_fasttravel, 0,
		func() -> PackedStringArray: return PackedStringArray(["on", "off"])))
	_add(ConsoleCommand.new("cthulhu", "cthulhu [spawn | omen | gaze [distance] | minions | leave | reset | off <part>]", "CON_HELP_CTHULHU",
		_cmd_cthulhu, 0, func() -> PackedStringArray: return PackedStringArray(["spawn", "omen", "gaze", "minions", "leave", "reset", "off"])))
	_add(ConsoleCommand.new("wraith", "wraith [amount] [distance] | spawn [amount] | status | clear", "CON_HELP_WRAITH", _cmd_wraith, 0,
		func() -> PackedStringArray: return PackedStringArray(["spawn", "status", "clear"])))
	_add(ConsoleCommand.new("goblin", "goblin [amount] [distance] | spawn [amount] | status | mouths | mouth [amount] | clear", "CON_HELP_GOBLIN", _cmd_goblin, 0,
		func() -> PackedStringArray: return PackedStringArray(["spawn", "status", "mouths", "mouth", "clear"])))
	_add(ConsoleCommand.new("ogre", "ogre [axe|hammer|maul|greatsword|labrys] [distance] | clear", "CON_HELP_OGRE", _cmd_ogre, 0,
		func() -> PackedStringArray: return PackedStringArray(["axe", "hammer", "maul", "greatsword", "labrys", "clear"])))
	_add(ConsoleCommand.new("guardian", "guardian [status | find | tp | wake | kill | reset]", "CON_HELP_GUARDIAN", _cmd_guardian, 0,
		func() -> PackedStringArray: return PackedStringArray(["status", "find", "tp", "wake", "kill", "reset"])))
	_add(ConsoleCommand.new("trail", "trail [tp]", "CON_HELP_TRAIL", _cmd_trail, 0,
		func() -> PackedStringArray: return PackedStringArray(["tp"])))
	_add(ConsoleCommand.new("village", "village [tp [granja|aldea|villa|castillo] | trust <0-100> | grudge <0-100> | quest <fetch|hunt|rescue|escort|errand|beast>]", "CON_HELP_VILLAGE", _cmd_village, 0,
		func() -> PackedStringArray: return PackedStringArray(["tp", "trust", "grudge"])))
	_add(ConsoleCommand.new("settler", "settler [amount] [kit]", "CON_HELP_SETTLER", _cmd_settler, 0,
		func() -> PackedStringArray: return PackedStringArray(["kit"])))
	_add(ConsoleCommand.new("heal", "heal [amount]", "CON_HELP_HEAL", _cmd_heal))
	_add(ConsoleCommand.new("litter", "litter", "CON_HELP_LITTER", _cmd_litter))
	_add(ConsoleCommand.new("god", "god [on|off]", "CON_HELP_GOD", _cmd_god))
	_add(ConsoleCommand.new("notarget", "notarget [on|off]", "CON_HELP_NOTARGET", _cmd_notarget))
	_add(ConsoleCommand.new("noclip", "noclip", "CON_HELP_NOCLIP", _cmd_noclip))
	_add(ConsoleCommand.new("freebuild", "freebuild [on|off]", "CON_HELP_FREEBUILD", _cmd_freebuild))
	_add(ConsoleCommand.new("boat", "boat [blueprint] [distance]", "CON_HELP_BOAT", _cmd_boat, 0,
		func() -> PackedStringArray: return PackedStringArray(GridBlueprint.list_names())))
	_add(ConsoleCommand.new("sun", "sun <azimuth> [elevation] | sun auto <on|off>", "CON_HELP_SUN", _cmd_sun, 1))
	_add(ConsoleCommand.new("season", SEASON_USAGE, "CON_HELP_SEASON", _cmd_season, 0, _complete_season))
	_add(ConsoleCommand.new("time", "time [speed <1-120>]", "CON_HELP_TIME", _cmd_time))
	_add(ConsoleCommand.new("farm", "farm [speed <0.1-100>]", "CON_HELP_FARM", _cmd_farm))
	_add(ConsoleCommand.new("wake", "wake [on|off]", "CON_HELP_WAKE", _cmd_wake))
	_add(ConsoleCommand.new("spray", "spray [river] [on|off]", "CON_HELP_SPRAY", _cmd_spray))
	_add(ConsoleCommand.new("shadows", "shadows [on|off]", "CON_HELP_SHADOWS", _cmd_shadows))
	_add(ConsoleCommand.new("drift", "drift [factor]", "CON_HELP_DRIFT", _cmd_drift))
	_add(ConsoleCommand.new("damage", "damage [joules]", "CON_HELP_DAMAGE", _cmd_damage))
	_add(ConsoleCommand.new("anchors", "anchors [distance]", "CON_HELP_ANCHORS", _cmd_anchors))
	_add(ConsoleCommand.new("derelicts", "derelicts", "CON_HELP_DERELICTS", _cmd_derelicts))
	_add(ConsoleCommand.new("audio", "audio [event]", "CON_HELP_AUDIO", _cmd_audio))
	_add(ConsoleCommand.new("water", "water", "CON_HELP_WATER", _cmd_water))
	_add(ConsoleCommand.new("fauna", "fauna [on|off] [aves|tierra|agua]", "CON_HELP_FAUNA", _cmd_fauna, 0,
		func() -> PackedStringArray: return PackedStringArray(["on", "off", "aves", "tierra", "agua"])))
	_add(ConsoleCommand.new("perf", "perf [on|off]", "CON_HELP_PERF", _cmd_perf))
	_add(ConsoleCommand.new("grids", "grids", "CON_HELP_GRIDS", _cmd_grids))
	_add(ConsoleCommand.new("gridshapes", "gridshapes [on|off]", "CON_HELP_GRIDSHAPES", _cmd_gridshapes))
	_add(ConsoleCommand.new("relief", "relief [debug|probe|gain <x>|cos <x>]", "CON_HELP_RELIEF", _cmd_relief, 0,
		func() -> PackedStringArray: return PackedStringArray(["debug", "probe", "gain", "cos"])))
	_add(ConsoleCommand.new("scale", "scale [0.25-2.0]", "CON_HELP_SCALE", _cmd_scale))
	_add(ConsoleCommand.new("terrain", TERRAIN_USAGE, "CON_HELP_TERRAIN", _cmd_terrain))
	_add(ConsoleCommand.new("spawn", "spawn <creature> [amount] [distance] [variant]", "CON_HELP_SPAWN", _cmd_spawn, 1,
		_complete_animals, _complete_animals))
	_add(ConsoleCommand.new("ai", "ai [radius]", "CON_HELP_AI", _cmd_ai))
	_add(ConsoleCommand.new("die", "die", "CON_HELP_DIE", _cmd_die))
	_add(ConsoleCommand.new("sever", "sever [0-1|auto]", "CON_HELP_SEVER", _cmd_sever))
	_add(ConsoleCommand.new("blood", "blood", "CON_HELP_BLOOD", _cmd_blood))
	_add(ConsoleCommand.new("cut", CUT_USAGE, "CON_HELP_CUT", _cmd_cut, 0, _complete_cuts, _complete_cuts))
	_add(ConsoleCommand.new("status", "status [<id> [left|right|zone] [seconds] | remove [id]]", "CON_HELP_STATUS",
		_cmd_status, 0, _complete_status,
		func() -> PackedStringArray: return StatusEffectData.ids()))
	_add(ConsoleCommand.new("toon", TOON_USAGE, "CON_HELP_TOON", _cmd_toon, 0, _complete_toon))
	_add(ConsoleCommand.new("needs", "needs [<name> <value> | fill | empty | pause [on|off] | rate <x>]",
		"CON_HELP_NEEDS", _cmd_needs, 0, _complete_needs))
	_add(ConsoleCommand.new("xp", XP_USAGE, "CON_HELP_XP", _cmd_xp, 0, _complete_xp))
	_add(ConsoleCommand.new("fps", "fps [n]", "CON_HELP_FPS", _cmd_fps))
	_add(ConsoleCommand.new("save", "save [name] [note...]", "CON_HELP_SAVE", _cmd_save, 0, SaveSlots.names))
	_add(ConsoleCommand.new("load", "load <name>", "CON_HELP_LOAD", _cmd_load, 1, SaveSlots.names))
	_add(ConsoleCommand.new("saves", "saves", "CON_HELP_SAVES", _cmd_saves))
	_add(ConsoleCommand.new("delsave", "delsave <name>", "CON_HELP_DELSAVE", _cmd_delsave, 1, SaveSlots.names))
	_add(ConsoleCommand.new("protect", "protect <name> [on|off]", "CON_HELP_PROTECT", _cmd_protect, 1,
		SaveSlots.names))


const XP_USAGE := "xp [add <n> | level <n> | attr <name> <n> | respec]"
const SEASON_USAGE := "season [spring|summer|autumn|winter|<day>] | season speed <x> | season perf [leaves|cold|meadow|none]"
const TERRAIN_USAGE := "terrain [collision <lods>] [normalmap on|off] [blocks 16|32] [shadowlod <lod>|all] [horizon on|off] [shader on|off]"
const CUT_USAGE := "cut [arm|forearm|thigh|shin] [left|right]"


# --- Partidas -----------------------------------------------------------------------------------

## save [nombre] [nota...]: sin nombre, encima de la partida en juego. Guardar tarda unos fotogramas
## (el terreno): contesta al empezar y avisa al acabar.
func _cmd_save(args: PackedStringArray) -> String:
	var slot := SaveSlots.sanitize(args[0]) if not args.is_empty() else GameManager.current_slot
	if slot == "":
		return _paint(COLOR_ERR, tr("CON_SAVE_NO_SLOT"))
	if SaveSlots.is_protected(slot):
		return _paint(COLOR_ERR, tr("SAVES_IS_PROTECTED") % slot)
	var note := " ".join(args.slice(1)) if args.size() > 1 else ""
	_save_async(slot, note)
	return _paint(COLOR_MUTED, tr("CON_SAVE_STARTED") % slot)


func _save_async(slot: String, note: String) -> void:
	var ok: bool = await GameManager.save_game(slot, note)
	if ok:
		_print(_paint(COLOR_OK, tr("SAVES_SAVED") % slot))
	else:
		_err(tr("SAVES_SAVE_FAILED") % slot)


func _cmd_load(args: PackedStringArray) -> String:
	var slot := SaveSlots.sanitize(args[0])
	if not SaveSlots.exists(slot):
		return _paint(COLOR_ERR, tr("CON_SAVE_NOT_FOUND") % args[0])
	if not GameManager.load_game(slot):
		return _paint(COLOR_ERR, tr("CON_LOAD_FAILED") % slot)
	return _paint(COLOR_OK, tr("CON_LOAD_DONE") % slot)


## Una línea por partida: nombre (▶ la que está en juego), fecha, personaje, protegida y nota.
func _cmd_saves(_args: PackedStringArray) -> String:
	var saves := SaveSlots.list()
	if saves.is_empty():
		return _paint(COLOR_MUTED, tr("SAVES_EMPTY"))
	var lines := PackedStringArray()
	for meta in saves:
		var slot: String = meta.slot
		var line := ("▶ " if slot == GameManager.current_slot else "  ") + _paint(COLOR_INFO, slot)
		var details := PackedStringArray([str(meta.get("timestamp", "")).replace("T", " ").left(16)])
		if str(meta.get("character", "")) != "":
			details.append(str(meta.character))
		if bool(meta.get("protected", false)):
			details.append(tr("SAVES_PROTECTED"))
		line += "  " + _paint(COLOR_MUTED, " · ".join(details))
		if str(meta.get("note", "")) != "":
			line += "  " + str(meta.note)
		lines.append(line)
	return "\n".join(lines)


func _cmd_delsave(args: PackedStringArray) -> String:
	var slot := SaveSlots.sanitize(args[0])
	if not SaveSlots.exists(slot):
		return _paint(COLOR_ERR, tr("CON_SAVE_NOT_FOUND") % args[0])
	if SaveSlots.is_protected(slot):
		return _paint(COLOR_ERR, tr("SAVES_IS_PROTECTED") % slot)
	if not GameManager.delete_save(slot):
		return _paint(COLOR_ERR, tr("CON_DELSAVE_FAILED") % slot)
	return _paint(COLOR_OK, tr("SAVES_DELETED") % slot)


func _cmd_protect(args: PackedStringArray) -> String:
	var slot := SaveSlots.sanitize(args[0])
	if not SaveSlots.exists(slot):
		return _paint(COLOR_ERR, tr("CON_SAVE_NOT_FOUND") % args[0])
	var on := args.size() < 2 or args[1].to_lower() != "off"
	if not SaveSlots.set_protected(slot, on):
		return _paint(COLOR_ERR, tr("SAVES_SAVE_FAILED") % slot)
	return _paint(COLOR_OK, tr("CON_PROTECT_DONE") % [slot, tr("SAVES_PROTECTED") if on else tr("CON_PROTECT_OFF")])


func _cmd_time(args: PackedStringArray) -> String:
	if not args.is_empty():
		if args.size() != 2 or args[0] != "speed" or not args[1].is_valid_float():
			return _paint(COLOR_ERR, tr("CON_USAGE") % "time [speed <1-120>]")
		var value := args[1].to_float()
		if not is_finite(value) or value < 1.0 or value > WorldTime.MAX_SPEED:
			return _paint(COLOR_ERR, tr("CON_USAGE") % "time speed <1-120>")
		WorldTime.set_speed(value)
	return _paint(COLOR_INFO, tr("CON_TIME_SPEED") % WorldTime.speed)


## Lo rápido que crecen los cultivos y que pasa todo en el ganado (FarmingRules.growth_speed y
## livestock_speed), solo en esta sesión: no se guarda en data/farming/farming_rules.tres y al reiniciar
## vuelve a lo de allí.
func _cmd_farm(args: PackedStringArray) -> String:
	var rules := FarmingRules.current()
	if not args.is_empty():
		if args.size() != 2 or args[0] != "speed" or not args[1].is_valid_float():
			return _paint(COLOR_ERR, tr("CON_USAGE") % "farm [speed <0.1-100>]")
		var value := args[1].to_float()
		if not is_finite(value) or value < 0.1 or value > 100.0:
			return _paint(COLOR_ERR, tr("CON_USAGE") % "farm speed <0.1-100>")
		rules.growth_speed = value
		rules.livestock_speed = value
		return _paint(COLOR_INFO, tr("CON_FARM_SPEED") % rules.growth_speed)
	# Sin argumentos, también el campo más cercano al jugador (CropField.debug_text).
	var out := _paint(COLOR_INFO, tr("CON_FARM_SPEED") % rules.growth_speed)
	var player := _get_player()
	var nearest: CropField = null
	if player != null:
		for node in get_tree().get_nodes_in_group(CropField.GROUP):
			var field := node as CropField
			if field != null and (nearest == null or field.global_position.distance_to(player.global_position)
					< nearest.global_position.distance_to(player.global_position)):
				nearest = field
	var count := get_tree().get_nodes_in_group(CropField.GROUP).size()
	if nearest != null:
		out += "\n" + _paint(COLOR_MUTED, tr("CON_FARM_NEAREST") % [count, nearest.debug_text()])
	return out


## Los dos factores que cruzan los cuatro loops del mar, mas la ganancia global. Si el mar suena
## raro, aqui se ve si es por la mezcla o por los clips.
## Los factores que cruzan las camas del agua. Si el agua suena rara, aqui se ve si es cosa de la
## mezcla o de los clips.
func _cmd_water(_args: PackedStringArray) -> String:
	# El planeta del jugador es el que se oye; PlanetaryBody ya mantiene cual es el mas cercano.
	var player := _get_player()
	var loader = player.planet if player != null else null
	var amb: WaterAmbience = loader.water_ambience if loader != null else null
	if amb == null:
		return _paint(COLOR_ERR, tr("CON_WATER_NO_BED"))
	var kind := tr("CON_WATER_LAKE" if amb.last_is_lake else "CON_WATER_SEA")
	var out := _paint(COLOR_INFO, tr("CON_WATER_TITLE")) + "\n"
	out += "  %-13s [color=%s]%.2f[/color]  (%s)\n" % [tr("CON_WATER_STILL"), COLOR_OK, amb.last_gain, kind]
	out += "  %-13s [color=%s]%.2f[/color]  (%s)\n" % [tr("CON_WATER_SHORE"), COLOR_OK, amb.last_shore, tr("CON_WATER_SHORE_RANGE")]
	out += "  %-13s [color=%s]%.2f[/color]  (%s)\n" % [tr("CON_WATER_STORM"), COLOR_OK, amb.last_storm, tr("CON_WATER_STORM_RANGE")]
	out += "  %-13s [color=%s]%.2f[/color]" % [tr("CON_WATER_RIVER"), COLOR_OK, amb.last_river]
	return out


## Diagnostico del audio. Sin argumento, el estado del pool y la mezcla del clima: si
## dropped_no_voice sube en juego normal el pool se queda corto, y si sube dropped_budget es que
## un evento se esta pidiendo en rafaga y su cooldown lo esta tapando.
func _cmd_audio(args: PackedStringArray) -> String:
	if args.size() >= 1:
		var event_id := StringName(args[0])
		if not AudioManager.has_event(event_id):
			return _paint(COLOR_ERR, tr("CON_AUDIO_NO_EVENT") % args[0])
		var player := _get_player()
		if player == null:
			return _paint(COLOR_ERR, tr("CON_NO_PLAYER"))
		if AudioManager.play_3d(event_id, player.global_position) == null:
			return _paint(COLOR_INFO, tr("CON_AUDIO_DROPPED") % args[0])
		return _paint(COLOR_OK, tr("CON_AUDIO_PLAYING") % args[0])

	var out := _paint(COLOR_INFO, tr("CON_AUDIO_TITLE")) + "\n"
	for key in AudioManager.get_debug_stats():
		out += "  %s: [color=%s]%s[/color]\n" % [key, COLOR_OK,
			AudioManager.get_debug_stats()[key]]

	var weather := _get_weather()
	var amb: WeatherAmbience = weather.ambience if weather != null else null
	if amb != null:
		var roof := tr("CON_AUDIO_SHELTERED" if amb.last_sheltered else "CON_AUDIO_OPEN_SKY")
		out += _paint(COLOR_INFO, tr("CON_AUDIO_WEATHER")) + "\n"
		out += "  %s [color=%s]%.2f[/color]  (%s)\n" % [tr("CON_AUDIO_RAIN"), COLOR_OK, amb.last_rain, roof]
		out += "  %s [color=%s]%.2f[/color]\n" % [tr("CON_AUDIO_WIND"), COLOR_OK, amb.last_wind]
		out += "  blizzard [color=%s]%.2f[/color]  hush [color=%s]%.2f[/color]\n" % [COLOR_OK, amb.last_blizzard,
			COLOR_OK, amb.last_hush]
	return out.strip_edges()


func _cmd_help(args: PackedStringArray) -> String:
	if args.size() >= 1:
		var cmd: ConsoleCommand = _commands.get(args[0].to_lower())
		if cmd == null:
			return _paint(COLOR_ERR, tr("CON_NO_COMMAND") % args[0])
		return "[color=%s]%s[/color]\n  %s" % [COLOR_INFO, cmd.usage, tr(cmd.description)]
	var names := _commands.keys()
	names.sort()
	var out := _paint(COLOR_INFO, tr("CON_COMMANDS")) + "\n"
	for n in names:
		var c: ConsoleCommand = _commands[n]
		out += "  [color=%s]%s[/color] — %s\n" % [COLOR_OK, c.usage, tr(c.description)]
	return (out + _paint(COLOR_MUTED, tr("CON_PATTERN_HELP"))).strip_edges()


func _cmd_clear(_args: PackedStringArray) -> String:
	_output.clear()
	return ""


## Edits an isolated copy; the normal player save persists it after applying.
func _cmd_character(args: PackedStringArray) -> String:
	if not args.is_empty():
		return _paint(COLOR_ERR, tr("CON_USAGE") % "character")
	var player := _get_player()
	if GameManager.current_state != GameManager.State.PLAYING or get_tree().paused \
			or not is_instance_valid(player) or player.get("appearance_rig") == null:
		return _paint(COLOR_ERR, tr("CON_CHARACTER_NEEDS_GAME"))
	if _is_open:
		_set_visible(false)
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
		_info(tr("CON_CHARACTER_APPLIED"))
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
		return _paint(COLOR_ERR, tr("CON_NO_INVENTORY"))
	var id := StringName(args[0])
	var item_data: ItemData = ItemCatalog.get_item(id)
	if item_data == null:
		return _paint(COLOR_ERR, tr("CON_UNKNOWN_ITEM") % args[0])
	var amount := 1
	if args.size() >= 2 and args[1].is_valid_int():
		amount = maxi(1, args[1].to_int())
	var excess: int = player.inventory.add_item(item_data, amount)
	var added := amount - excess
	if excess > 0:
		return _paint(COLOR_OK, tr("CON_ADDED_FULL") % [args[0], added, excess])
	return _paint(COLOR_OK, tr("CON_ADDED") % [args[0], added])


func _cmd_items(args: PackedStringArray) -> String:
	ItemCatalog.get_item(&"")
	var filter := args[0].to_lower() if args.size() >= 1 else ""
	var ids := ItemCatalog.items.keys().map(func(k): return str(k))
	if filter != "":
		if _is_pattern(filter):
			var found: Variant = _match_pattern(filter, PackedStringArray(ids))
			if found == null:
				return _paint(COLOR_ERR, tr("CON_PATTERN_BAD_REGEX") % filter)
			ids = found
		else:
			ids = ids.filter(func(s): return filter in s.to_lower())
	ids.sort()
	if ids.is_empty():
		return _paint(COLOR_MUTED, tr("CON_NO_MATCHES"))
	return _paint(COLOR_INFO, tr("CON_ITEMS_COUNT") % ids.size()) + "\n" + " ".join(ids)


func _cmd_weather(args: PackedStringArray) -> String:
	var wc := _get_weather()
	if wc == null:
		return _paint(COLOR_ERR, tr("CON_NO_WEATHER"))
	var sub := args[0].to_lower()
	if sub == "reset":
		wc.clear_force()
		return _paint(COLOR_OK, tr("CON_WEATHER_RELEASED"))
	if sub == "list":
		return "%s %s\n%s %s" % [_paint(COLOR_INFO, tr("CON_WEATHER_EVENTS")), " ".join(wc.get_event_names()),
			_paint(COLOR_INFO, tr("CON_WEATHER_CURRENT")), wc.get_current_weather_name()]
	if sub not in wc.get_event_names():
		return _paint(COLOR_ERR, tr("CON_UNKNOWN_WEATHER") % args[0])
	wc.force_weather(sub)
	return _paint(COLOR_OK, tr("CON_WEATHER_FORCED") % sub)


## Nieve: sin argumentos, cómo va (nieve reciente, la del suelo, la que levanta el viento, el viento y
## la que lleva encima el jugador); fresh fija la nieve reciente (baja la cota) y body la de las personas.
func _cmd_snow(args: PackedStringArray) -> String:
	var wc := _get_weather() as WeatherController
	if wc == null:
		return _paint(COLOR_ERR, tr("CON_NO_WEATHER"))
	var people := wc.get_character_snow()
	if args.size() >= 2 and args[0].to_lower() == "fresh":
		wc.set_fresh_snow(float(args[1]))
		return _paint(COLOR_OK, tr("CON_SNOW_SET") % wc.get_fresh_snow())
	if args.size() >= 2 and args[0].to_lower() == "body" and people != null:
		people.set_all(float(args[1]))
		return _paint(COLOR_OK, tr("CON_SNOW_BODY_SET") % clampf(float(args[1]), 0.0, 1.0))
	var player := _get_player()
	var on_you := people.amount_of(player) if people != null and player != null else 0.0
	return _paint(COLOR_INFO, tr("CON_SNOW_STATUS") % [wc.get_fresh_snow(), wc.get_ground_snow(),
		wc.get_drift(), wc.get_wind_speed(), on_you])


## Espectros (Wraith). Con un número (o nada) suelta un grupo delante, en el suelo a la altura del
## jugador: dentro de una cueva, en ella (no encima, en la superficie). spawn se lo pide al
## WraithDirector (fuera de la vista, como cuando salen solos), status dice cómo va su cuenta y clear
## los quita a todos.
func _cmd_wraith(args: PackedStringArray) -> String:
	return _cave_monsters(args, Wraith.SCENE_PATH, Wraith.WRAITH_GROUP, &"wraith_director", "CON_WRAITH")


## Trasgos (Goblin): lo mismo que los espectros, con su director (GoblinDirector).
## Un ogro delante (en el suelo, a [distance] m, 14 si no se dice), con el arma que se pida o una al azar;
## clear los quita.
func _cmd_ogre(args: PackedStringArray) -> String:
	var player := _get_player() as PlayerController
	if player == null or player.planet == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER_PLANET"))
	if args.size() > 0 and args[0].to_lower() == "clear":
		var gone := 0
		for node in get_tree().get_nodes_in_group(Ogre.OGRE_GROUP):
			node.queue_free()
			gone += 1
		return _paint(COLOR_OK, tr("CON_OGRE_CLEARED") % gone)
	const WEAPONS := {"axe": 0, "hammer": 1, "maul": 2, "greatsword": 3, "labrys": 4}
	var item: ItemData = null
	var distance := 14.0
	for arg in args:
		if WEAPONS.has(arg.to_lower()):
			item = load(Ogre.WEAPONS[WEAPONS[arg.to_lower()]]) as ItemData
		elif arg.is_valid_float():
			distance = clampf(arg.to_float(), 4.0, 60.0)
	var up := -player.gravity_direction.normalized()
	var forward := (-player.camera.global_basis.z).slide(up).normalized()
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
		return _paint(COLOR_ERR, tr("CON_WRAITH_NO_ROOM"))
	var ogre := (load(Ogre.OGRE_SCENE) as PackedScene).instantiate() as Ogre
	if item != null:
		ogre.weapon = item
	get_tree().current_scene.add_child(ogre)
	if item != null:
		ogre.equip(item)
	ogre.planets = player.planets
	ogre.corpse_duration = 120.0
	ogre.global_position = hit.position + up * 0.3
	ogre.look_at(ogre.global_position + forward, up)
	ogre.add_to_group("floating_origin")
	return _paint(COLOR_OK, tr("CON_OGRE_SPAWNED") % String(ogre.weapon.id if ogre.weapon != null else &"-"))


func _cmd_goblin(args: PackedStringArray) -> String:
	if args.size() > 0 and args[0].to_lower() in ["mouths", "mouth"]:
		var outside := get_tree().get_first_node_in_group(&"cave_mouth_goblins") as CaveMouthGoblins
		if outside == null:
			return _paint(COLOR_ERR, tr("CON_GOBLIN_NO_DIRECTOR"))
		if args[0].to_lower() == "mouths":
			return _paint(COLOR_OK, outside.describe())
		var wanted := clampi(args[1].to_int(), 1, 12) if args.size() > 1 and args[1].is_valid_int() else -1
		var made := outside.spawn_nearest(wanted)
		if made == 0:
			return _paint(COLOR_ERR, tr("CON_GOBLIN_NO_MOUTH"))
		return _paint(COLOR_OK, tr("CON_GOBLIN_MOUTH_SPAWNED") % made)
	return _cave_monsters(args, Goblin.GOBLIN_SCENE, Goblin.GOBLIN_GROUP, &"goblin_director", "CON_GOBLIN")


## Los comandos de los monstruos de las cuevas: [scene_path] y [group] de la especie, el grupo de su
## WraithDirector y el prefijo de sus textos ([texts]_SPAWNED, _CLEARED, _NO_DIRECTOR).
func _cave_monsters(args: PackedStringArray, scene_path: String, group: StringName, director_group: StringName,
		texts: String) -> String:
	var player := _get_player() as PlayerController
	if player == null or player.planet == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER_PLANET"))
	if args.size() > 0 and args[0].to_lower() == "clear":
		var gone := 0
		for node in get_tree().get_nodes_in_group(group):
			node.queue_free()
			gone += 1
		return _paint(COLOR_OK, tr(texts + "_CLEARED") % gone)
	var director := get_tree().get_first_node_in_group(director_group) as WraithDirector
	if args.size() > 0 and args[0].to_lower() in ["spawn", "status"]:
		if director == null:
			return _paint(COLOR_ERR, tr(texts + "_NO_DIRECTOR"))
		if args[0].to_lower() == "status":
			return _paint(COLOR_OK, director.describe())
		var wanted := clampi(args[1].to_int(), 1, 12) if args.size() > 1 and args[1].is_valid_int() else -1
		var made := director.spawn_group(wanted)
		if made == 0:
			return _paint(COLOR_ERR, tr("CON_WRAITH_NO_SPOT"))
		return _paint(COLOR_OK, tr(texts + "_SPAWNED") % made)
	var count := clampi(args[0].to_int(), 1, 12) if args.size() > 0 and args[0].is_valid_int() else 6
	var distance := clampf(args[1].to_float(), 3.0, 60.0) if args.size() > 1 and args[1].is_valid_float() else 12.0
	var scene: PackedScene = load(scene_path)
	var up := -player.gravity_direction.normalized()
	var forward := (-player.camera.global_basis.z).slide(up).normalized()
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
		wraith.planets = player.planets
		wraith.corpse_duration = 120.0
		wraith.global_position = hit.position + up * 0.3
		wraith.look_at(wraith.global_position - (player.global_position - wraith.global_position).slide(up), up)
		wraith.add_to_group("floating_origin")
		if leader == null:
			leader = wraith
		else:
			wraith.join_group(leader)
		placed += 1
	if placed == 0:
		return _paint(COLOR_ERR, tr("CON_WRAITH_NO_ROOM"))
	return _paint(COLOR_OK, tr(texts + "_SPAWNED") % placed)


## Cthulhu (CthulhuDirector): sin argumento dice dónde está; spawn trae la tormenta y lo saca en unos
## segundos a la distancia normal, gaze lo planta fuera del agua delante, leave lo hunde y reset quita
## la espera entre encuentros.
func _cmd_cthulhu(args: PackedStringArray) -> String:
	var director := get_tree().get_first_node_in_group(&"cthulhu_director") as CthulhuDirector
	if director == null:
		return _paint(COLOR_ERR, tr("CON_NO_CTHULHU"))
	var sub := args[0].to_lower() if args.size() > 0 else ""
	match sub:
		"spawn":
			if not director.summon():
				return _paint(COLOR_ERR, director.describe())
		"omen":
			if not director.summon(CthulhuDirector.OMEN_TIME):
				return _paint(COLOR_ERR, director.describe())
		"gaze":
			var distance := args[1].to_float() if args.size() > 1 and args[1].is_valid_float() else 420.0
			return _paint(COLOR_OK, director.summon_facing(clampf(distance, 150.0, 1500.0)))
		"minions":
			return _paint(COLOR_OK, director.launch_minions())
		"off":
			return _paint(COLOR_INFO, director.debug_toggle(args[1].to_lower() if args.size() > 1 else ""))
		"leave":
			director.dismiss()
		"reset":
			director.dismiss(true)
			director.restore_save_data({})
	return _paint(COLOR_INFO, director.describe())


## El guardián de las bajadas al nivel 2 de las cuevas (CaveGuardian): estado, la bajada más cercana
## (find, o tp para ir a su sala), sacarlo (wake), matarlo (kill) o devolverlo a la vida (reset).
func _cmd_guardian(args: PackedStringArray) -> String:
	var guardian := CaveGuardian.of(get_tree())
	if guardian == null:
		return _paint(COLOR_ERR, tr("CON_GUARDIAN_NONE"))
	var sub := args[0].to_lower() if args.size() > 0 else "status"
	match sub:
		"find", "tp":
			var found := guardian.find_descent()
			if found.is_empty():
				return _paint(COLOR_ERR, tr("CON_GUARDIAN_NO_DESCENT"))
			if sub == "tp":
				if not guardian.teleport_to(found):
					return _paint(COLOR_ERR, tr("CON_GUARDIAN_NO_DESCENT"))
				return _paint(COLOR_OK, tr("CON_GUARDIAN_TP_DONE"))
			return _paint(COLOR_INFO, tr("CON_GUARDIAN_FOUND") % [found.distance,
				tr("CON_GUARDIAN_CONNECTS") if found.connects else tr("CON_GUARDIAN_DEAD_END")])
		"wake":
			return _paint(COLOR_OK, tr("CON_GUARDIAN_WOKEN")) if guardian.wake() else _paint(COLOR_ERR, tr("CON_GUARDIAN_NO_WAKE"))
		"kill":
			guardian.debug_kill()
			return _paint(COLOR_OK, tr("CON_GUARDIAN_KILLED"))
		"reset":
			guardian.debug_reset()
			return _paint(COLOR_OK, tr("CON_GUARDIAN_RESET"))
	return _paint(COLOR_OK, guardian.describe())


func _cmd_tp(args: PackedStringArray) -> String:
	var player := _get_player()
	if player == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	for a in args.slice(0, 3):
		if not a.is_valid_float():
			return _paint(COLOR_ERR, tr("CON_TP_INVALID"))
	var pos := Vector3(args[0].to_float(), args[1].to_float(), args[2].to_float())
	player.global_position = pos
	return _paint(COLOR_OK, tr("CON_TP_DONE") % str(pos))


## Viaje rápido de depuración (FastTravel): Ctrl + clic en el mapa del mundo. Se guarda en los ajustes.
func _cmd_fasttravel(args: PackedStringArray) -> String:
	var on := not FastTravel.is_enabled()
	if args.size() >= 1:
		on = args[0].to_lower() in ["on", "1", "true"]
	Settings.set_value(FastTravel.SETTING, on)
	Settings.save()
	return _paint(COLOR_OK, tr("CON_FASTTRAVEL") % ("ON" if on else "OFF"))


## La senda del mundo más cercana (Planet.get_trail_network): a cuántos metros y en qué rumbo, o con
## "tp" el jugador de pie sobre ella.
func _cmd_trail(args: PackedStringArray) -> String:
	var player := _get_player()
	var loader = player.planet if player != null else null
	var core: Planet = loader.planet if loader != null else null
	if core == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	var trails := core.get_trail_network()
	if trails.is_empty():
		return _paint(COLOR_ERR, tr("CON_TRAIL_NONE"))
	var frame := core.voxel_terrain.global_transform
	var up := (frame.affine_inverse() * (player as Node3D).global_position).normalized()
	var best := up
	var best_d := INF
	for line: PackedVector3Array in trails.strokes:
		for p in line:
			var d := p.distance_squared_to(up)
			if d < best_d:
				best_d = d
				best = p
	if args.size() > 0 and args[0] == "tp":
		var radius := preload("res://scripts/player/new_game_landing.gd").new().surface_radius_at(core, best)
		if not is_finite(radius):
			return _paint(COLOR_ERR, tr("CON_TRAIL_TP_FAIL"))
		player.global_position = frame * (best * (radius + 1.0))
		player.velocity = Vector3.ZERO
		player.movement.velocity = Vector3.ZERO
		return _paint(COLOR_OK, tr("CON_TRAIL_TP_DONE"))
	var north := (Vector3.UP - up * up.y).normalized()
	var to := (best - up).slide(up)
	var heading := fposmod(rad_to_deg(atan2(to.dot(north.cross(up)), to.dot(north))), 360.0)
	return _paint(COLOR_INFO, tr("CON_TRAIL_NEAREST") % [sqrt(best_d) * core.radius, heading])


## El poblado más cercano (Planet.get_settlements): cuál, a cuántos metros y en qué rumbo, o con "tp" el
## jugador de pie en su plaza.
## Colonos de prueba: vecinos de los poblados más cercanos que se quedan a vivir donde está el jugador
## (SettlementCompanions.spawn_settlers); con kit, con las herramientas de todos los oficios.
func _cmd_settler(args: PackedStringArray) -> String:
	var player := _get_player() as Node3D
	var companions := get_tree().get_first_node_in_group(SettlementCompanions.GROUP) as SettlementCompanions
	if player == null or companions == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	var amount := 1
	var kit := false
	for arg in args:
		if arg == "kit":
			kit = true
		elif arg.is_valid_int() and int(arg) > 0:
			amount = int(arg)
		else:
			return _paint(COLOR_ERR, tr("CON_USAGE") % "settler [amount] [kit]")
	var made := companions.spawn_settlers(amount, player.global_position, kit)
	if made.is_empty():
		return _paint(COLOR_ERR, tr("CON_SETTLER_NONE") % SettlementCompanions.MAX_SETTLERS)
	return _paint(COLOR_OK, tr("CON_SETTLER_DONE") % [made.size(), companions.settler_count(),
		SettlementCompanions.MAX_SETTLERS])


func _cmd_village(args: PackedStringArray) -> String:
	var player := _get_player()
	var loader = player.planet if player != null else null
	var core: Planet = loader.planet if loader != null else null
	if core == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	var field := core.get_settlements()
	if field.is_empty():
		return _paint(COLOR_ERR, tr("CON_VILLAGE_NONE"))
	var frame := core.voxel_terrain.global_transform
	var up := (frame.affine_inverse() * (player as Node3D).global_position).normalized()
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
			return _paint(COLOR_ERR, tr("CON_VILLAGE_NO_TEMPLATE") % args[1])
	var plan: Dictionary = field.villages[nearest]
	var center: Vector3 = plan.center
	if args.size() > 0 and args[0] == "tp":
		var radius := preload("res://scripts/player/new_game_landing.gd").new().surface_radius_at(core, center)
		if not is_finite(radius):
			return _paint(COLOR_ERR, tr("CON_TRAIL_TP_FAIL"))
		player.global_position = frame * (center * (radius + 1.0))
		player.velocity = Vector3.ZERO
		player.movement.velocity = Vector3.ZERO
		return _paint(COLOR_OK, tr("CON_VILLAGE_TP_DONE"))
	var manager := (loader as Node).get_node_or_null(^"Settlements") as SettlementManager
	if args.size() > 1 and args[0] == "trust" and manager != null:
		var relations := manager.relations
		relations.add(nearest, clampf(float(args[1]), 0.0, SettlementRelations.MAX_TRUST) - relations.trust(nearest))
		return _paint(COLOR_OK, tr("CON_VILLAGE_TRUST_DONE") % roundi(relations.trust(nearest)))
	if args.size() > 1 and args[0] == "grudge" and manager != null:
		# El rencor del poblado más cercano: desde 10 no hablan, desde 25 la guardia va a por el jugador.
		var relations := manager.relations
		relations.offend(nearest, clampf(float(args[1]), 0.0, SettlementRelations.GRUDGE_MAX) - relations.grudge(nearest), 0.0)
		return _paint(COLOR_OK, tr("CON_VILLAGE_GRUDGE_DONE") % roundi(relations.grudge(nearest)))
	if args.size() > 1 and args[0] == "quest" and manager != null:
		return _village_quest(manager, nearest, player as Node3D, args[1].to_lower())
	var template := SettlementField.template(plan.template)
	var north := (Vector3.UP - up * up.y).normalized()
	var to := (center - up).slide(up)
	var heading := fposmod(rad_to_deg(atan2(to.dot(north.cross(up)), to.dot(north))), 360.0)
	var text := tr("CON_VILLAGE_NEAREST") % [
		tr(template.display_name) if template != null else str(plan.template), (plan.buildings as Array).size(),
		center.distance_to(up) * core.radius, heading, (field.villages as Array).size()]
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
	return _paint(COLOR_INFO, text)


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
		return _paint(COLOR_ERR, tr("CON_VILLAGE_QUEST_KINDS") % ", ".join(SettlementQuests.KINDS.keys()))
	var village := manager.village_of(v)
	var best: Villager
	if village != null:
		for villager in village.villagers:
			if is_instance_valid(villager) and (best == null or villager.global_position.distance_to(player.global_position)
					< best.global_position.distance_to(player.global_position)):
				best = villager
	if best == null:
		return _paint(COLOR_ERR, tr("CON_VILLAGE_QUEST_NOBODY"))
	var quest := manager.quests.force_offer(best.resident, v, village.name, village.prey_near(SettlementQuests.SCOUT_REACH), kind)
	if quest.is_empty():
		return _paint(COLOR_ERR, tr("CON_VILLAGE_QUEST_NOBODY"))
	return _paint(COLOR_OK, tr("CON_VILLAGE_QUEST_FORCED") % [best.resident.get("name", ""),
		VillagerTalk.quest_status(quest, player.get("inventory") as Inventory)])


func _cmd_heal(args: PackedStringArray) -> String:
	var hc := _get_health()
	if hc == null:
		return _paint(COLOR_ERR, tr("CON_NO_HEALTH"))
	var amount: float = hc.max_health
	if args.size() >= 1 and args[0].is_valid_float():
		amount = args[0].to_float()
	hc.heal(amount)
	var combat := _get_combat()
	if args.is_empty() and combat != null and combat.body_damage != null:
		combat.body_damage.restore()
		combat.status.restore()
	return _paint(COLOR_OK, tr("CON_HEALED") % [str(amount), str(hc.health), str(hc.max_health)])


func _cmd_needs(args: PackedStringArray) -> String:
	var player := _get_player()
	var needs: SurvivalNeeds = player.get("needs") if player != null else null
	if needs == null:
		return _paint(COLOR_ERR, tr("CON_NO_NEEDS"))
	if args.is_empty():
		var lines := PackedStringArray()
		for need in SurvivalNeeds.NAMES:
			lines.append("  %s: %.2f" % [need, needs.get_value(need)])
		var title := tr("CON_NEEDS_TITLE_PAUSED" if needs.paused else "CON_NEEDS_TITLE") % str(needs.rate)
		return "%s\n%s\n  %s\n  %s" % [_paint(COLOR_INFO, title), "\n".join(lines),
			tr("CON_NEEDS_FELT") % [needs.felt_temperature, needs.temperature_word(),
				roundi(needs.shelter * 100.0), tr("UI_YES" if needs.submerged else "UI_NO")],
			tr("CON_NEEDS_WATER") % [needs.water, needs.water_capacity(), _water_word(player)]]
	var sub := args[0].to_lower()
	match sub:
		"fill":
			needs.refill()
			return _paint(COLOR_OK, tr("CON_NEEDS_FILLED"))
		"empty":
			for need in ["hunger", "thirst", "rest", "sanity", "oxygen"]:
				needs.set_value(need, 0.0)
			return _paint(COLOR_OK, tr("CON_NEEDS_EMPTIED"))
		"pause":
			needs.paused = args[1].to_lower() in ["on", "1", "true"] if args.size() >= 2 else not needs.paused
			return _paint(COLOR_OK, tr("CON_NEEDS_PAUSED" if needs.paused else "CON_NEEDS_RUNNING"))
		"rate":
			if args.size() < 2 or not args[1].is_valid_float():
				return _paint(COLOR_ERR, tr("CON_NEEDS_RATE_USAGE"))
			needs.rate = maxf(args[1].to_float(), 0.0)
			return _paint(COLOR_OK, tr("CON_NEEDS_RATE") % str(needs.rate))
	var need := sub
	if not SurvivalNeeds.NAMES.has(need):
		return _paint(COLOR_ERR, tr("CON_UNKNOWN_NEED") % [args[0], ", ".join(SurvivalNeeds.NAMES)])
	if args.size() < 2 or not args[1].is_valid_float():
		return _paint(COLOR_INFO, "%s: %.2f" % [need, needs.get_value(need)])
	needs.set_value(need, args[1].to_float())
	return _paint(COLOR_OK, "%s → %.2f." % [need, needs.get_value(need)])


func _cmd_xp(args: PackedStringArray) -> String:
	var progression := Progression.of(_get_player())
	if progression == null:
		return _paint(COLOR_ERR, tr("CON_NO_PROGRESSION"))
	if args.is_empty():
		var lines := PackedStringArray()
		for attribute in Progression.ATTRIBUTES:
			lines.append("  %s: %d" % [attribute, progression.get_attribute(attribute)])
		return "%s\n%s" % [_paint(COLOR_INFO, tr("CON_XP_TITLE") % [progression.level, progression.xp,
			progression.xp_to_next(), progression.points]), "\n".join(lines)]
	match args[0].to_lower():
		"add":
			if args.size() < 2 or not args[1].is_valid_float():
				return _paint(COLOR_ERR, XP_USAGE)
			progression.recover(args[1].to_float())
		"level":
			if args.size() < 2 or not args[1].is_valid_int():
				return _paint(COLOR_ERR, XP_USAGE)
			progression.set_level(args[1].to_int())
		"attr":
			if args.size() < 3 or not args[2].is_valid_int():
				return _paint(COLOR_ERR, XP_USAGE)
			if not Progression.ATTRIBUTES.has(StringName(args[1].to_lower())):
				return _paint(COLOR_ERR, tr("CON_UNKNOWN_ATTRIBUTE") % [args[1],
					", ".join(PackedStringArray(Progression.ATTRIBUTES))])
			progression.set_attribute(StringName(args[1].to_lower()), args[2].to_int())
		"respec":
			progression.respec()
		_:
			return _paint(COLOR_ERR, XP_USAGE)
	return _paint(COLOR_OK, tr("CON_XP_TITLE") % [progression.level, progression.xp, progression.xp_to_next(),
		progression.points])


func _complete_xp() -> PackedStringArray:
	var options := PackedStringArray(["add", "level", "attr", "respec"])
	for attribute in Progression.ATTRIBUTES:
		options.append(String(attribute))
	return options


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


func _cmd_god(args: PackedStringArray) -> String:
	var hc := _get_health()
	if hc == null:
		return _paint(COLOR_ERR, tr("CON_NO_HEALTH"))
	if args.size() >= 1:
		hc.invincible = args[0].to_lower() in ["on", "1", "true"]
	else:
		hc.invincible = not hc.invincible
	return _paint(COLOR_OK, tr("CON_GOD") % ("ON" if hc.invincible else "OFF"))


## Construir gratis: bloques, colocables y blueprints no gastan nada (ni devuelven al quitarlos).
func _cmd_freebuild(args: PackedStringArray) -> String:
	if args.size() >= 1:
		BuildingSystem.free_build = args[0].to_lower() in ["on", "1", "true"]
	else:
		BuildingSystem.free_build = not BuildingSystem.free_build
	return _paint(COLOR_OK, tr("CON_FREEBUILD") % ("ON" if BuildingSystem.free_build else "OFF"))


## Un barco guardado (blueprint) ya hecho y gratis, flotando delante: su popa a [distance] m (8 por
## defecto) por donde mira la cámara y la proa hacia allí, como al colocarlo. Sin nombre, la lista.
func _cmd_boat(args: PackedStringArray) -> String:
	var names := GridBlueprint.list_names()
	if args.is_empty():
		return _paint(COLOR_INFO, tr("CON_BOAT_LIST") % ", ".join(names))
	var player := _get_player() as PlayerController
	if player == null or player.planet == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER_PLANET"))
	var bp_name := args[0]
	if not GridBlueprint.exists(bp_name):
		return _paint(COLOR_ERR, tr("CON_BOAT_UNKNOWN") % [bp_name, ", ".join(names)])
	var data := GridBlueprint.load_from_disk(bp_name)
	if data.is_empty():
		return _paint(COLOR_ERR, tr("GRID_CANT_READ") % bp_name)
	var planet := player.planet
	if not planet.planet.has_water:
		return _paint(COLOR_ERR, tr("CON_BOAT_NO_WATER"))
	# Siempre suelto (un barco), aunque se guardara fijo.
	data = data.duplicate()
	data["dynamic"] = true
	var size := GridBlueprint.get_size(data)
	var gap := clampf(args[1].to_float(), 0.0, 300.0) if args.size() >= 2 and args[1].is_valid_float() else 8.0
	var up := -player.gravity_direction.normalized()
	var forward := -player.camera.global_basis.z
	forward = (forward - up * forward.dot(up)).normalized()
	var center: Vector3 = planet.global_position
	var sea: float = planet.planet.radius - planet.planet.water_radius
	var guess := player.global_position + forward * (gap + size.z * 0.5)
	var surface := center + (guess - center).normalized() * sea
	up = (surface - center).normalized()
	forward = (forward - up * forward.dot(up)).normalized()
	var right := up.cross(forward).normalized()
	# Que quepa la quilla: nada (terreno, otro barco) por encima de lo que cala a lo sumo (media altura).
	var query := PhysicsRayQueryParameters3D.create(surface + up * 3.0, surface - up * maxf(size.y * 0.5, 1.0))
	query.collision_mask = PhysicsLayers.WORLD
	if not player.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		return _paint(COLOR_ERR, tr("CON_BOAT_NO_WATER"))
	# Un poco por encima del agua: cae y se asienta a su calado.
	var origin := surface + up * 0.3 - right * (size.x * 0.5) - forward * (size.z * 0.5)
	var grids := GridBlueprint.instantiate(data, planet, origin, Basis(right, up, forward), false, bp_name)
	if grids.is_empty():
		return _paint(COLOR_ERR, tr("GRID_CANT_READ") % bp_name)
	var blocks := 0
	for grid: GridBase in grids:
		blocks += grid.get_block_count()
	return _paint(COLOR_OK, tr("CON_BOAT_SPAWNED") % [bp_name, blocks])


## Las criaturas ignoran al jugador (para mirar peleas con compañeros y aldeanos). Al activarlo, las
## que ya iban a por él lo sueltan.
func _cmd_notarget(args: PackedStringArray) -> String:
	if args.size() >= 1:
		AIController.ignore_player = args[0].to_lower() in ["on", "1", "true"]
	else:
		AIController.ignore_player = not AIController.ignore_player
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
	return _paint(COLOR_OK, tr("CON_NOTARGET") % ("ON" if AIController.ignore_player else "OFF"))


func _cmd_noclip(_args: PackedStringArray) -> String:
	var player := _get_player()
	if player == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	player.free_flight_enabled = not player.free_flight_enabled
	if player.free_flight_enabled and player.get("free_flight_controller") != null and player.camera != null:
		player.free_flight_controller.orientation = Quaternion(player.camera.global_transform.basis)
	return _paint(COLOR_OK, tr("CON_NOCLIP") % ("ON" if player.free_flight_enabled else "OFF"))


func _cmd_sun(args: PackedStringArray) -> String:
	var sun := _get_sun()
	if sun == null:
		return _paint(COLOR_ERR, tr("CON_NO_SUN"))
	if args[0].to_lower() == "auto":
		var on := args.size() >= 2 and args[1].to_lower() in ["on", "1", "true"]
		sun.auto_rotate = on
		return _paint(COLOR_OK, tr("CON_SUN_AUTO") % ("ON" if on else "OFF"))
	if not args[0].is_valid_float():
		return _paint(COLOR_ERR, tr("CON_USAGE") % "sun <azimuth 0-360> [elevation 0-90] | sun auto on/off")
	sun.auto_rotate = false
	sun._set_azimuth(args[0].to_float())
	if args.size() >= 2 and args[1].is_valid_float():
		sun._set_elevation(args[1].to_float())
	return _paint(COLOR_OK, tr("CON_SUN_PLACED") % [sun.sun_azimuth_deg, sun.sun_elevation_deg])


## Fase local a la que salta cada estación: brotes, pleno verano, pleno color del otoño, pelado.
const SEASON_JUMPS := {"spring": 0.07, "summer": 0.38, "autumn": 0.6, "winter": 0.85}


func _cmd_season(args: PackedStringArray) -> String:
	var sun := _get_sun()
	if sun == null:
		return _paint(COLOR_ERR, tr("CON_NO_SUN"))
	var player := _get_player()
	var loader = player.planet if player != null else null
	var local: Vector3 = player.global_position - loader.global_position if loader != null else Vector3.UP
	if not args.is_empty() and args[0].to_lower() == "perf":
		return _season_perf(args)
	if not args.is_empty():
		var arg := args[0].to_lower()
		if arg == "speed":
			if args.size() < 2 or not args[1].is_valid_float():
				return _paint(COLOR_ERR, tr("CON_USAGE") % "season speed <x> (1 = normal)")
			sun.season_speed = maxf(args[1].to_float(), 0.0)
		elif SEASON_JUMPS.has(arg):
			# En el sur la misma estación cae medio año más tarde.
			var phase: float = SEASON_JUMPS[arg] - Seasons.local_phase(local, 0.0)
			sun.set_day_of_year(fposmod(phase, 1.0) * sun.year_days())
		elif arg.is_valid_float():
			sun.set_day_of_year(arg.to_float())
		else:
			return _paint(COLOR_ERR, tr("CON_USAGE") % SEASON_USAGE)
		sun._update_sun()
		# Tras un salto de fecha el tiempo se sortea con la estación nueva.
		var weather := _get_weather()
		if arg != "speed" and weather != null and weather.has_method("reroll"):
			weather.reroll()
	var phase: float = sun.year_phase()
	var here := Seasons.local_phase(local, phase)
	var latitude := Seasons.latitude_deg(local)
	var out := _paint(COLOR_INFO, tr("CON_SEASON_DATE") % [sun.day_of_year, sun.year_days(), sun.declination_deg(),
		sun.season_speed]) + "\n"
	var season_name := tr("SEASON_" + String(Seasons.KEYS[Seasons.season_index(here)]).to_upper())
	out += "  " + tr("CON_SEASON_HERE") % [absf(latitude), tr("COMPASS_N" if latitude >= 0.0 else "COMPASS_S"),
		_paint(COLOR_OK, season_name), Seasons.daylight_hours(latitude, sun.declination_deg()),
		roundi(Seasons.strength(local) * 100.0)]
	return out


## season perf [leaves|cold|meadow|none]: alterna esa parte de la estación como en verano (solo en
## los shaders) para aislar lo que cuesta; none la vuelve a poner entera. Sin parte, dice cuáles están
## apagadas.
func _season_perf(args: PackedStringArray) -> String:
	if args.size() >= 2:
		var part := args[1].to_lower()
		if part == "none":
			Seasons.set_debug_off(0)
		elif Seasons.DEBUG_OFF.has(part):
			Seasons.set_debug_off(Seasons.debug_off ^ int(Seasons.DEBUG_OFF[part]))
		else:
			return _paint(COLOR_ERR, tr("CON_USAGE") % "season perf [leaves|cold|meadow|none]")
	var off := PackedStringArray()
	for part: String in Seasons.DEBUG_OFF:
		if Seasons.debug_off & int(Seasons.DEBUG_OFF[part]):
			off.append(part)
	if off.is_empty():
		return _paint(COLOR_MUTED, tr("CON_SEASON_FULL"))
	return _paint(COLOR_OK, tr("CON_SEASON_AS_SUMMER") % ", ".join(off))


func _complete_season() -> PackedStringArray:
	return PackedStringArray(Seasons.KEYS + ["speed", "perf"])


## Enciende o apaga el perfilado. Apagado, los report_cost repartidos por el juego no hacen nada
## y el detector de picos ni siquiera pide estadísticas al terreno.
func _cmd_perf(args: PackedStringArray) -> String:
	if args.is_empty():
		DebugStats.profiling = not DebugStats.profiling
	else:
		DebugStats.profiling = args[0].to_lower() in ["on", "1", "true"]
	if not DebugStats.profiling:
		return _paint(COLOR_MUTED, tr("CON_PERF_OFF"))
	return "%s %s" % [_paint(COLOR_OK, tr("CON_PERF_ON")), tr("CON_PERF_ON_HINT")]


## Escala de render 3D. Es la biseccion de la fase 'dibujo': si un pico se cae al bajar la escala el
## cuello es de pixel (fill), y si no se mueve es envio de comandos o driver.
func _cmd_scale(args: PackedStringArray) -> String:
	var vp := get_viewport()
	if not args.is_empty():
		if not args[0].is_valid_float():
			return _paint(COLOR_ERR, tr("CON_USAGE") % "scale <0.25-2.0>")
		vp.scaling_3d_scale = clampf(args[0].to_float(), 0.25, 2.0)
	var size := vp.get_visible_rect().size
	return _paint(COLOR_OK, tr("CON_SCALE") % [vp.scaling_3d_scale,
		int(size.x * vp.scaling_3d_scale), int(size.y * vp.scaling_3d_scale),
		int(size.x), int(size.y)])


## Colisión y normalmaps de detalle de todos los VoxelLodTerrain. collision_lod_count 0 = colisión en
## TODOS los LOD (medido); solo afecta a los bloques que se mallen a partir de ahora.
func _cmd_terrain(args: PackedStringArray) -> String:
	var terrains := get_tree().root.find_children("*", "VoxelLodTerrain", true, false)
	if terrains.is_empty():
		return _paint(COLOR_ERR, tr("CON_NO_TERRAIN"))
	var i := 0
	while i + 1 < args.size():
		var key := args[i].to_lower()
		var value := args[i + 1].to_lower()
		if key == "shader":
			# Todos los bloques comparten el Shader: con cambiarle el código basta. Al volver a uno
			# ya compilado, unos segundos con el pipeline de reserva (docs/terrain_materials.md).
			if not value in ["on", "off", "1", "0", "true", "false"] or not _set_terrain_shader(terrains, value in ["on", "1", "true"]):
				return _paint(COLOR_ERR, tr("CON_USAGE") % TERRAIN_USAGE)
			i += 2
			continue
		for t: VoxelLodTerrain in terrains:
			if key == "collision" and value.is_valid_int():
				t.collision_lod_count = maxi(value.to_int(), 0)
			elif key == "normalmap":
				t.normalmap_enabled = value in ["on", "1", "true"]
			elif key == "blocks" and value in ["16", "32"]:
				# Remalla el terreno entero (unos 40 s). Con 32 hay un tercio menos de bloques y de
				# draws (medido: -0,7 ms de CPU de render), pero cada bloque del instancer y cada
				# remallado al cavar abarca ocho veces más volumen.
				t.mesh_block_size = value.to_int()
			elif key in ["shadowlod", "shadow"] and "shadow_casting_max_lod" in t \
					and (value.is_valid_int() or value == "all"):
				# LOD más grueso cuyos bloques proyectan sombra (módulo parcheado); "all" = todos.
				# Mirando hacia el barco el sol añadía ~860 dibujos de bloques lejanos al pase de sombra.
				t.set("shadow_casting_max_lod", 32 if value == "all" else maxi(value.to_int(), 0))
			elif key == "horizon" and "horizon_culling_enabled" in t:
				# Descarte de los bloques tapados por la curvatura del planeta (PlanetLoader._setup_horizon_culling).
				# Sin radio de esfera maciza (planeta sin buscar) no hace nada.
				t.set("horizon_culling_enabled", value in ["on", "1", "true"])
			else:
				return _paint(COLOR_ERR, tr("CON_USAGE") % TERRAIN_USAGE)
		i += 2
	var out := _paint(COLOR_INFO, tr("CON_TERRAINS"))
	for t: VoxelLodTerrain in terrains:
		var owner_name: String = t.owner.name if t.owner != null else t.name
		out += "\n  %s: %s" % [owner_name, tr("CON_TERRAIN_LINE") % [
			tr("CON_TERRAIN_ALL") if t.collision_lod_count == 0 else str(t.collision_lod_count), t.lod_count,
			"on" if t.normalmap_enabled else "off"]]
		if "shadow_casting_max_lod" in t:
			out += " · shadowlod %d" % int(t.get("shadow_casting_max_lod"))
		if "horizon_culling_enabled" in t:
			if t.get("horizon_culling_enabled"):
				var st: Dictionary = t.get_statistics()
				out += " · horizon %d/%d bloques ocultos (r %.0f)" % [int(st.get("horizon_culled_blocks", 0)),
					int(st.get("horizon_tested_blocks", 0)), float(t.get("horizon_occluder_radius"))]
				var skip := str(st.get("horizon_skip_reason", ""))
				if not skip.is_empty():
					out += " [%s]" % skip
			else:
				out += " · horizon off"
		var shader := _terrain_shader(t)
		if shader != null:
			out += " · shader %s" % ("off" if shader.has_meta(&"full_code") else "on")
	return out


## El Shader del material del terreno (planet_biomes.gdshader), o null.
func _terrain_shader(terrain: VoxelLodTerrain) -> Shader:
	var material := terrain.material as ShaderMaterial
	if material == null or material.shader == null \
			or not material.shader.resource_path.ends_with("planet_biomes.gdshader"):
		return null
	return material.shader


## `terrain shader off`: el fragmento del terreno pasa a gris liso, con la luz de siempre (light() y
## el vértice no cambian), para ver en el juego lo que cuesta su shader; `on` lo devuelve. El código
## original se guarda en el propio Shader mientras está apagado.
func _set_terrain_shader(terrains: Array, on: bool) -> bool:
	var done := false
	for t: VoxelLodTerrain in terrains:
		var shader := _terrain_shader(t)
		if shader == null:
			continue
		done = true
		if on and shader.has_meta(&"full_code"):
			shader.code = shader.get_meta(&"full_code")
			shader.remove_meta(&"full_code")
		elif not on and not shader.has_meta(&"full_code"):
			var code := shader.code
			var a := code.find("void fragment() {")
			var b := code.find("void light()")
			if a < 0 or b < a:
				return false
			shader.set_meta(&"full_code", code)
			shader.code = code.substr(0, a) + TERRAIN_FLAT_FRAGMENT + code.substr(b)
	return done


## Fragmento mínimo de `terrain shader off`: gris liso, y los varyings que lee light() (la sombra del
## horizonte del planeta), para que la luz sea la de siempre.
const TERRAIN_FLAT_FRAGMENT := """void fragment() {
	vec3 up = normalize(world_pos - (center - u_world_offset));
	v_planet_up_view = normalize((VIEW_MATRIX * vec4(up, 0.0)).xyz);
	v_surface_radius = max(radius + height, radius + 0.001);
	v_fragment_ao = 1.0;
	v_snow_sparkle = 0.0;
	ALBEDO = vec3(0.3);
	ROUGHNESS = 0.8;
	AO = 1.0;
	AO_LIGHT_AFFECT = 0.0;
	METALLIC = 0.0;
}

"""


## Techo de FPS. Sin vsync el frame corre tan rapido como la GPU deje, asi que fijar el ritmo separa
## un paron de verdad de la variacion normal.
func _cmd_fps(args: PackedStringArray) -> String:
	if not args.is_empty():
		if not args[0].is_valid_int():
			return _paint(COLOR_ERR, tr("CON_FPS_USAGE"))
		Engine.max_fps = maxi(args[0].to_int(), 0)
	if Engine.max_fps == 0:
		return _paint(COLOR_MUTED, tr("CON_FPS_UNCAPPED"))
	return _paint(COLOR_OK, tr("CON_FPS_CAP") % Engine.max_fps)


func _cmd_toon(args: PackedStringArray) -> String:
	if _toon.is_empty():
		for key: StringName in [&"toon_amount", &"toon_threshold", &"toon_softness", &"toon_gradient"]:
			_toon[key] = float(ProjectSettings.get_setting("shader_globals/" + key)["value"])
	var next := _toon.duplicate()
	if args.is_empty():
		next[&"toon_amount"] = 0.0 if next[&"toon_amount"] > 0.0 else 1.0
	var i := 0
	while i < args.size():
		var word := args[i].to_lower()
		word = TOON_ALIASES.get(word, word)
		if word in ["on", "off"]:
			next[&"toon_amount"] = 1.0 if word == "on" else 0.0
			i += 1
		elif word.is_valid_float():
			next[&"toon_amount"] = clampf(word.to_float(), 0.0, 1.0)
			i += 1
		elif TOON_KEYS.has(word) and i + 1 < args.size() and args[i + 1].is_valid_float():
			var key: StringName = TOON_KEYS[word]
			var value := maxf(args[i + 1].to_float(), 0.0)
			next[key] = minf(value, 1.0) if key == &"toon_gradient" else value
			i += 2
		else:
			return _paint(COLOR_ERR, tr("CON_USAGE") % TOON_USAGE)
	_toon = next
	for key: StringName in _toon:
		RenderingServer.global_shader_parameter_set(key, _toon[key])
	var amount: float = _toon[&"toon_amount"]
	return _paint(COLOR_OK if amount > 0.0 else COLOR_MUTED, tr("CON_TOON_STATUS") % [
		amount, _toon[&"toon_threshold"], _toon[&"toon_softness"], _toon[&"toon_gradient"]])


func _complete_toon() -> PackedStringArray:
	return PackedStringArray(["on", "off"] + TOON_KEYS.keys())


func _cmd_wake(args: PackedStringArray) -> String:
	if not args.is_empty():
		GridManager.wake_enabled = args[0].to_lower() in ["on", "1", "true"]
	return _paint(COLOR_OK if GridManager.wake_enabled else COLOR_MUTED, tr("CON_WAKE") % [
		"ON" if GridManager.wake_enabled else "OFF", GridManager.wake_stat_wakes, GridManager.wake_stat_points])


## A/B de GridBase.batch_shapes: con off, cada forma que entra o sale de un cuerpo de grid rehace su
## compuesto en Jolt, como antes. Lo notan una carga de partida y los impactos (damage dice cuánto tardó).
func _cmd_gridshapes(args: PackedStringArray) -> String:
	if not args.is_empty():
		GridBase.batch_shapes = args[0].to_lower() in ["on", "1", "true"]
	return _paint(COLOR_OK if GridBase.batch_shapes else COLOR_MUTED, tr("CON_GRIDSHAPES") % [
		"ON" if GridBase.batch_shapes else "OFF"])


func _cmd_spray(args: PackedStringArray) -> String:
	if not args.is_empty() and args[0].to_lower() == "river":
		if args.size() > 1:
			OceanSpray.rivers_enabled = args[1].to_lower() in ["on", "1", "true"]
		var active := OceanSpray.rivers_enabled and OceanSpray.enabled
		return _paint(COLOR_OK if active else COLOR_MUTED, tr("CON_RIVER_SPRAY") % [
			"ON" if active else "OFF", OceanSpray.stat_river_particles])
	if not args.is_empty():
		OceanSpray.enabled = args[0].to_lower() in ["on", "1", "true"]
	return _paint(COLOR_OK if OceanSpray.enabled else COLOR_MUTED, tr("CON_SPRAY") % [
		"ON" if OceanSpray.enabled else "OFF", OceanSpray.stat_bursts, OceanSpray.stat_particles])


func _cmd_shadows(args: PackedStringArray) -> String:
	var sun := _get_sun()
	var light: DirectionalLight3D = sun.get("sun_light") if sun != null else null
	if light == null:
		return _paint(COLOR_ERR, tr("CON_NO_SUN"))
	if not args.is_empty():
		light.shadow_enabled = args[0].to_lower() in ["on", "1", "true"]
	var elevation := rad_to_deg(asin(clampf(light.global_basis.z.normalized().dot(_local_up()), -1.0, 1.0))) if _local_up() != Vector3.ZERO else NAN
	return _paint(COLOR_OK if light.shadow_enabled else COLOR_MUTED, tr("CON_SHADOWS") % [
		"ON" if light.shadow_enabled else "OFF", elevation])


## Arriba local del jugador (desde el centro de su planeta), o cero sin jugador.
func _local_up() -> Vector3:
	var player := _get_player()
	var loader = player.planet if player != null else null
	if loader == null:
		return Vector3.ZERO
	return (player.global_position - loader.global_position).normalized()


func _cmd_drift(args: PackedStringArray) -> String:
	if not args.is_empty():
		if not args[0].is_valid_float():
			return _paint(COLOR_ERR, tr("CON_USAGE") % "drift [factor >= 0]")
		WaterHeightSampler.drift_scale = maxf(args[0].to_float(), 0.0)
		return _paint(COLOR_OK, tr("CON_DRIFT_SET") % WaterHeightSampler.drift_scale)
	return _drift_report()


## Lectura de la corriente tal y como la ven jugador y barco: separa "no llega la fuerza" de "la
## fuerza es minúscula", que a ojo son indistinguibles.
func _drift_report() -> String:
	var out := "[color=%s]drift ×%.2f[/color]\n" % [COLOR_INFO, WaterHeightSampler.drift_scale]
	var player := _get_player()
	if player == null:
		return out + _paint(COLOR_ERR, tr("CON_NO_PLAYER"))

	var sampler: WaterHeightSampler = player.water_sampler
	if sampler != null:
		out += "  " + tr("CON_DRIFT_SEA") % [
			sampler.wave_amplitude, sampler.wave_steepness,
			sampler.wave_speed, sampler.wave_base_length] + "\n"
		out += "  " + tr("CON_DRIFT_GATES") % [
			sampler.last_exposure, sampler.last_ocean_weight,
			sampler.last_shore_presence, sampler.last_amp_effective] + "\n"
		out += "  " + tr("CON_DRIFT_CURRENT") % [sampler.last_current_scale,
			WaterHeightSampler.CURRENT_RIVER_FRAC, WaterHeightSampler.CURRENT_COAST_FRAC] + "\n"

	var flow: Vector3 = player._water_flow
	var up := Vector3.UP
	if player.planet != null:
		up = (player.global_position - player.planet.global_position).normalized()
	var flow_tan := flow - up * flow.dot(up)
	out += "  " + tr("CON_DRIFT_PLAYER") % [
		flow.length(), flow_tan.length(), tr("UI_YES" if player.movement.is_swimming else "UI_NO")] + "\n"

	var boat = player._platform_body
	if boat == null or not is_instance_valid(boat):
		return out + _paint(COLOR_MUTED, "  " + tr("CON_DRIFT_NO_BOAT"))

	var bw: Vector3 = boat.last_water_flow
	var bv: Vector3 = boat.linear_velocity
	var rel := bv - bw
	var accel := 0.0
	if boat.mass > 0.0:
		accel = rel.length() * boat.linear_drag * boat.last_displaced_mass / boat.mass
	out += "  " + tr("CON_DRIFT_BOAT") % [bw.length(), bv.length(), rel.length()] + "\n"
	out += "  " + tr("CON_DRIFT_MASS") % [boat.mass, boat.last_displaced_mass, accel] + "\n"

	# Velocidad horizontal respecto al agua: la que decide si se emite estela.
	var bup: Vector3 = (boat.global_position - boat.planet_node.global_pos).normalized() \
		if boat.planet_node else Vector3.UP
	var rel_h := (rel - bup * rel.dot(bup)).length()
	out += "  " + tr("CON_DRIFT_WAKE") % [boat.get_wake_points().size(), rel_h, DynamicGridBody.WAKE_MIN_SPEED] + "\n"
	out += "  " + tr("CON_DRIFT_BUOYANCY") % boat.last_wave_samples
	return out


func _get_health() -> Node:
	var player := _get_player()
	if player == null:
		return null
	return player.get("health_component")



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


func _complete_animals() -> PackedStringArray:
	return PackedStringArray(SPAWN_SCENES.keys())


## Suelta animales o monstruos sobre el terreno delante del jugador, repartidos en abanico. Quedan fuera del
## pool de fauna (no se reciclan por distancia) y su cadáver dura dos minutos para despellejarlo.
## Salen como una manada (join_group); una palabra que no sea número es la variante para todos.
func _cmd_spawn(args: PackedStringArray) -> String:
	var player := _get_player() as PlayerController
	if player == null or player.planet == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER_PLANET"))
	var kind := args[0].to_lower()
	if not SPAWN_SCENES.has(kind):
		return _paint(COLOR_ERR, tr("CON_UNKNOWN_ANIMAL") % [kind, ", ".join(SPAWN_SCENES.keys())])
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
	var forward := -player.camera.global_basis.z
	forward = (forward - up * forward.dot(up)).normalized()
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
		animal.planets = player.planets
		animal.corpse_duration = 120.0
		animal.global_position = hit.position + up * 1.2
		animal.add_to_group("floating_origin")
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
				return _paint(COLOR_ERR, tr("CON_NO_VARIANT") % [kind, variant_id,
					", ".join(known) if not known.is_empty() else tr("CON_NONE")])
		placed += 1
	return _paint(COLOR_OK, tr("CON_SPAWNED") % [placed, kind + (" " + variant_id if variant_id != "" else ""),
		distance])


func _cmd_ai(args: PackedStringArray) -> String:
	var player := _get_player() as Node3D
	if player == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER"))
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
		return _paint(COLOR_MUTED, tr("CON_AI_NONE") % radius)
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


func _cmd_die(_args: PackedStringArray) -> String:
	var hc := _get_health() as HealthComponent
	if hc == null:
		return _paint(COLOR_ERR, tr("CON_NO_HEALTH"))
	hc.invincible = false
	hc.take_damage(hc.health + 1.0)
	return _paint(COLOR_OK, tr("CON_DIED"))


func _get_combat() -> PlayerCombat:
	var player := _get_player() as PlayerController
	return player.combat if player != null else null


func _cmd_blood(_args: PackedStringArray) -> String:
	var player := _get_player() as Node3D
	if player == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	return _paint(COLOR_OK, BloodPool.report(player.global_position))


func _cmd_litter(_args: PackedStringArray) -> String:
	var player := _get_player() as Node3D
	if player == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	return _paint(COLOR_OK, GroundPickup.report(player))


func _cmd_sever(args: PackedStringArray) -> String:
	if not args.is_empty():
		if args[0].to_lower() == "auto":
			BodyDamage.sever_chance = -1.0
		elif args[0].is_valid_float():
			BodyDamage.sever_chance = clampf(args[0].to_float(), 0.0, 1.0)
		else:
			return _paint(COLOR_ERR, tr("CON_USAGE") % "sever [0-1|auto]")
	var chance := BodyDamage.sever_chance
	if chance < 0.0:
		return _paint(COLOR_OK, tr("CON_SEVER_NATURAL"))
	return _paint(COLOR_OK, tr("CON_SEVER_CHANCE") % roundi(chance * 100.0))


## Por dónde corta cada parte: el miembro (BodyDamage) y si es por arriba (el brazo entero desde el
## hombro, la pierna desde el muslo) o por abajo (el antebrazo, la espinilla).
const CUT_PARTS := {"arm": ["arm", true], "forearm": ["arm", false], "thigh": ["leg", true],
	"shin": ["leg", false]}


func _complete_cuts() -> PackedStringArray:
	return PackedStringArray(CUT_PARTS.keys())


func _cmd_cut(args: PackedStringArray) -> String:
	var combat := _get_combat()
	if combat == null or combat.body_damage == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	var part: String = args[0].to_lower() if args.size() >= 1 else CUT_PARTS.keys().pick_random()
	if not CUT_PARTS.has(part):
		return _paint(COLOR_ERR, tr("CON_CUT_UNKNOWN") % CUT_USAGE)
	var side: String = args[1].to_lower() if args.size() >= 2 else ["left", "right"].pick_random()
	var left := side != "right"
	var zone := StringName(("left_" if left else "right_") + String(CUT_PARTS[part][0]))
	if SettingsManager.gore_level() != SettingsManager.GORE_FULL:
		return _paint(COLOR_ERR, tr("CON_CUT_GORE_OFF"))
	if not combat.body_damage.sever_zone(zone, CUT_PARTS[part][1]):
		return _paint(COLOR_ERR, tr("CON_CUT_ALREADY"))
	return _paint(COLOR_OK, tr("CON_CUT_DONE").format({"part": tr("CON_PART_" + part.to_upper()),
		"side": tr("CON_SIDE_LEFT" if left else "CON_SIDE_RIGHT")}))


func _complete_status() -> PackedStringArray:
	var out := StatusEffectData.ids()
	out.append("remove")
	return out


func _cmd_status(args: PackedStringArray) -> String:
	var combat := _get_combat()
	if combat == null or combat.status == null:
		return _paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	var status := combat.status
	var known := ", ".join(StatusEffectData.ids())
	if args.is_empty():
		if status.effects().is_empty():
			return _paint(COLOR_OK, tr("CON_STATUS_NONE_AVAILABLE") % known)
		var lines := PackedStringArray()
		for effect in status.effects():
			lines.append(tr("CON_STATUS_LINE") % [effect.label(), ceili(effect.remaining), effect.severity])
		return _paint(COLOR_OK, "\n".join(lines))
	if args[0].to_lower() == "remove":
		if args.size() < 2:
			status.restore()
			return _paint(COLOR_OK, tr("CON_STATUS_NONE"))
		if not status.remove(StringName(args[1])):
			return _paint(COLOR_ERR, tr("CON_STATUS_NOT_HAD") % args[1])
		return _paint(COLOR_OK, tr("CON_STATUS_CURED") % args[1])
	var data := StatusEffectData.find(StringName(args[0]))
	if data == null:
		return _paint(COLOR_ERR, tr("CON_STATUS_UNKNOWN") % known)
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
			return _paint(COLOR_ERR, tr("CON_STATUS_UNKNOWN_ZONE") % [arg, ", ".join(PackedStringArray(BodyDamage.ZONES))])
	if data.per_zone and zone == &"":
		zone = [&"left_leg", &"right_leg"].pick_random()
	var effect := status.apply(data.id, zone, 0.5, seconds)
	if effect == null:
		return _paint(COLOR_ERR, tr("CON_STATUS_FAILED"))
	return _paint(COLOR_OK, "%s: %d s." % [effect.label(), ceili(effect.remaining)])


func _complete_item_ids() -> PackedStringArray:
	ItemCatalog.get_item(&"")
	var ids := PackedStringArray()
	for k in ItemCatalog.items.keys():
		ids.append(str(k))
	return ids

func _complete_weather() -> PackedStringArray:
	var wc := _get_weather()
	var out := PackedStringArray(["reset", "list"])
	if wc != null:
		for e in wc.get_event_names():
			out.append(str(e))
	return out


## Alcance (m) del rayo de puntería del comando 'damage'.
const DAMAGE_RAY_LEN := 40.0


## Daño controlado sobre el bloque apuntado. Existe porque la ventana en la que un impacto MELLA
## sin romper es estrecha y no se acierta embistiendo: aquí la energía se elige a mano y se puede
## repetir el mismo golpe hasta ver los escalones de daño.
func _cmd_damage(args: PackedStringArray) -> String:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return _paint(COLOR_ERR, tr("CON_NO_CAMERA"))

	var from := camera.global_position
	var dir := -camera.global_transform.basis.z
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * DAMAGE_RAY_LEN)
	query.collision_mask = 3
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return _paint(COLOR_ERR, tr("CON_AIM_NOTHING") % DAMAGE_RAY_LEN)

	var collider = hit["collider"]
	if not (collider is Node) or not (collider as Node).has_meta("grid_id"):
		return _paint(COLOR_ERR, tr("CON_NOT_A_GRID") % str(collider))

	var grid: GridBase = GridManager.get_grid_for_block(collider as Node3D)
	if grid == null:
		return _paint(COLOR_ERR, tr("CON_GRID_UNREGISTERED") % (collider as Node).get_meta("grid_id"))

	# El punto de impacto cae JUSTO en la cara del bloque: hay que entrar un poco o world_to_cell
	# devuelve la celda vecina, que suele estar vacía.
	var point: Vector3 = hit["position"] + dir * (grid.cell_size * 0.25)
	var cell := grid.world_to_cell(point)
	if not grid.has_block(cell):
		return _paint(COLOR_ERR, tr("CON_NO_BLOCK") % [str(cell), grid.grid_id])

	if args.is_empty():
		return _damage_report(grid, cell)

	if not args[0].is_valid_float():
		return _paint(COLOR_ERR, tr("CON_USAGE") % "damage [joules]")

	var energy := maxf(args[0].to_float(), 0.0)
	var t0 := Time.get_ticks_usec()
	grid.begin_batch_edit()
	var result: Dictionary = grid.damage_sphere(point, energy)
	grid.end_batch_edit()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0

	var destroyed: int = (result["destroyed"] as Array).size()
	var out := _paint(COLOR_OK, tr("CON_DAMAGE_DONE") % [energy, grid.grid_id, str(cell), destroyed,
		int(result.get("damaged", 0)), result["spent"]]) + _paint(COLOR_MUTED, "  %.1f ms" % ms)
	if grid.has_block(cell):
		out += "\n" + _damage_report(grid, cell)
	return out


## Vida del bloque de una celda, con el escalón visual que le corresponde.
func _damage_report(grid: GridBase, cell: Vector3i) -> String:
	var info := grid.get_block(cell)
	var block_id: int = info["block_id"]
	var hp: float = info.get("hp", 1.0)
	var full := grid.impact_cost(block_id)
	return _paint(COLOR_INFO, tr("CON_DAMAGE_REPORT") % [grid.grid_id, str(cell), block_id, hp * 100.0, hp * full, full,
		ChunkMeshBuilder.damage_step(hp), ChunkMeshBuilder.DAMAGE_STEPS])


## Por qué NO se está retirando cada resto. Las cinco condiciones se evalúan juntas dentro de
## _update_derelict y desde fuera son indistinguibles entre sí: aquí van una a una.
## Por qué una especie no aparece: cuántos hay vivos, cuántos caben y en qué filtro se cae cada
## candidato. Sin esto, un spawn que no cuaja solo se puede diagnosticar dando vueltas por el mapa.
func _cmd_fauna(args: PackedStringArray) -> String:
	var spawners := get_tree().get_nodes_in_group(AmbientFaunaSpawner.GROUP)
	if spawners.is_empty():
		return _paint(COLOR_ERR, tr("CON_NO_SPAWNERS"))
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
		lines.append("%s  %s" % [_paint(COLOR_INFO, spawner.name), tr("CON_FAUNA_LINE") % [alive,
			mini(spawner.target_population(), roundi(spawner.target_population() * activity)),
			roundi(activity * 100.0), spawner._pool.size(), spawner.profile.spawn_radius]])
		var ground := spawner.habitat as GroundFaunaHabitat
		if ground == null:
			continue
		lines.append("[color=%s]   %s[/color]" % [COLOR_MUTED, ground.report()])
	return "
".join(lines)


## Apaga (o enciende) en caliente los spawners de un grupo, para ver lo que cuesta: apagado, cada
## criatura sale del juego (oculta, sin física ni proceso) y el spawner deja de reponerlas. Grupos:
## aves (pájaros, gaviotas, patos), tierra (NPC y fauna pequeña), agua (peces y fauna marina);
## sin grupo, todos.
func _toggle_fauna(spawners: Array, on: bool, group: String) -> String:
	if not (group in ["", "aves", "tierra", "agua"]):
		return _paint(COLOR_ERR, tr("CON_FAUNA_BAD_GROUP") % group)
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
	return _paint(COLOR_OK if on else COLOR_MUTED, tr("CON_FAUNA_ON" if on else "CON_FAUNA_OFF") % [what, touched])


## Abre (o cierra) el visor de grids. Cierra la consola: el visor suelta el ratón y bloquea al
## jugador por su cuenta, y lo devuelve como estaba al cerrarse.
func _cmd_grids(_args: PackedStringArray) -> String:
	if is_instance_valid(_grid_inspector):
		_grid_inspector.close()
		return ""
	if GameManager.current_state != GameManager.State.PLAYING:
		return _paint(COLOR_ERR, tr("CON_GRIDS_NEEDS_GAME"))
	_set_visible(false)
	_grid_inspector = GridInspector.new()
	get_tree().root.add_child(_grid_inspector)
	return ""


## Relieve con recorte de silueta de las construcciones (block_relief.gdshader). Sin argumento cuenta las
## superficies de las mallas de chunk: con el shader de relieve, con un ORMMaterial3D con heightmap que
## no pasó a él, y el resto. "debug" alterna el modo que pinta en rojo donde el rayo puede salir de la
## cara y en verde lo que se recorta.
func _cmd_relief(args: PackedStringArray) -> String:
	if not args.is_empty() and args[0].to_lower() == "probe":
		return _relief_probe()
	if args.size() >= 1 and args[0].to_lower() in ["gain", "cos"]:
		if args.size() >= 2 and args[1].is_valid_float():
			var value := args[1].to_float()
			if args[0].to_lower() == "gain":
				ChunkMeshBuilder.tune_relief(value, -1.0)
			else:
				ChunkMeshBuilder.tune_relief(-1.0, value)
		return _paint(COLOR_OK, "relief gain %.2f (tope %.0f cm), cos %.2f (rayo hasta %.1f veces la hondura)" % [
			ChunkMeshBuilder.relief_gain, ChunkMeshBuilder.RELIEF_MAX_DEPTH * 100.0, ChunkMeshBuilder.relief_min_cos,
			1.0 / ChunkMeshBuilder.relief_min_cos])
	if not args.is_empty() and args[0].to_lower() == "debug":
		var on := ChunkMeshBuilder.toggle_relief_debug()
		return _paint(COLOR_OK, "relief debug %s (%d materiales)" % ["on" if on else "off",
			ChunkMeshBuilder.relief_material_count()])
	var relief := 0
	var plain := 0
	var other := 0
	for grid: GridBase in GridManager._grids.values():
		if not is_instance_valid(grid):
			continue
		for instance: MeshInstance3D in grid._chunk_meshes.values():
			if not is_instance_valid(instance) or instance.mesh == null:
				continue
			for s in instance.mesh.get_surface_count():
				var mat := instance.mesh.surface_get_material(s)
				if mat is ShaderMaterial and (mat as ShaderMaterial).shader == ChunkMeshBuilder.RELIEF_SHADER:
					relief += 1
				elif mat is BaseMaterial3D and (mat as BaseMaterial3D).heightmap_enabled:
					plain += 1
				else:
					other += 1
	return _paint(COLOR_INFO, "relief: %d superficies con recorte, %d con heightmap sin recorte, %d otras (recorte %s)" % [
		relief, plain, other, "on" if ChunkMeshBuilder.relief_silhouette else "off"])


## relief probe: la cara de construcción del centro de la pantalla y, por arista, por qué recorta o no.
func _relief_probe() -> String:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return _paint(COLOR_ERR, "relief probe: sin cámara")
	var from := camera.global_position
	var to := from - camera.global_basis.z * 60.0
	var space := camera.get_world_3d().direct_space_state
	var exclude: Array[RID] = []
	var player := _get_player()
	if player is CollisionObject3D:
		exclude.append((player as CollisionObject3D).get_rid())
	for i in 8:
		var query := PhysicsRayQueryParameters3D.create(from, to)
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return _paint(COLOR_MUTED, "relief probe: no apuntas a ninguna construcción")
		var node := hit.collider as Node
		var grid_id := ""
		while node != null and grid_id == "":
			grid_id = str(node.get_meta("grid_id", ""))
			node = node.get_parent()
		var grid := GridManager.get_grid(grid_id) if grid_id != "" else null
		if grid != null:
			var report := ChunkMeshBuilder.relief_probe_report(grid, hit.position, hit.normal)
			print("[relief probe] ", report)
			return _paint(COLOR_INFO, report)
		exclude.append(hit.rid)
	return _paint(COLOR_MUTED, "relief probe: no apuntas a ninguna construcción")


func _cmd_derelicts(_args: PackedStringArray) -> String:
	var bodies := get_tree().get_nodes_in_group("dynamic_grid_body")
	if bodies.is_empty():
		return _paint(COLOR_MUTED, tr("CON_NO_DYNAMIC"))

	var out := _paint(COLOR_INFO, tr("CON_DERELICTS_TITLE") % [DynamicGridBody.DERELICT_MAX_BLOCKS,
		DynamicGridBody.DERELICT_SPEED, DynamicGridBody.DERELICT_DISTANCE, DynamicGridBody.DERELICT_SETTLE_TIME]) + "\n"

	for node in bodies:
		var body := node as DynamicGridBody
		var st: Dictionary = body.get_derelict_state()
		var gates := [
			_gate(tr("CON_GATE_SPLIT"), st["from_split"]),
			_gate(tr("CON_GATE_NO_PILOT"), not st["controlled"]),
			_gate(tr("CON_GATE_SIZE") % st["blocks"], int(st["blocks"]) <= DynamicGridBody.DERELICT_MAX_BLOCKS),
			_gate(tr("CON_GATE_STILL") % [st["speed"], st["spin"]],
				st["speed"] < DynamicGridBody.DERELICT_SPEED and st["spin"] < DynamicGridBody.DERELICT_SPEED),
			_gate(tr("CON_GATE_FAR") % st["distance"], st["distance"] > DynamicGridBody.DERELICT_DISTANCE),
		]
		out += "  %s · %s · t %.1f\n" % [body.name, " ".join(gates), st["timer"]]
	return out


## Una condición, verde si pasa y roja si es la que bloquea.
func _gate(label: String, ok: bool) -> String:
	return "[color=%s]%s[/color]" % [COLOR_OK if ok else COLOR_ERR, label]


## Estado de cimentación de la estructura apuntada. Existe porque "se derrumba de más" tiene causas
## opuestas que a ojo son idénticas: o el sondeo no encuentra los apoyos que sí existen, o los
## encuentra pero el alcance del voladizo se queda corto. Y de paso mide lo que cuesta sondear, que
## es lo que se nota como pico en el hilo de física.
func _cmd_anchors(args: PackedStringArray) -> String:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return _paint(COLOR_ERR, tr("CON_NO_CAMERA"))

	var reach := DAMAGE_RAY_LEN
	if not args.is_empty() and args[0].is_valid_float():
		reach = maxf(args[0].to_float(), 1.0)

	var from := camera.global_position
	var dir := -camera.global_transform.basis.z
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * reach)
	query.collision_mask = 3
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return _paint(COLOR_ERR, tr("CON_AIM_NOTHING") % reach + " " + tr("CON_ANCHORS_TRY_DISTANCE"))

	# Decir QUÉ se golpeó, no solo que no servía: apuntando a un casco enterrado lo normal es
	# llevarse el terreno por delante, y "eso no es una grid" a secas no lo distingue de un árbol.
	var collider = hit["collider"]
	var what := "null"
	if collider is Node:
		what = "%s '%s'" % [(collider as Node).get_class(), (collider as Node).name]
	var dist: float = from.distance_to(hit["position"])

	if not (collider is Node) or not (collider as Node).has_meta("grid_id"):
		return _paint(COLOR_ERR, tr("CON_ANCHORS_HIT_NOT_GRID") % [dist, what])

	var aimed := GridManager.get_grid_for_block(collider as Node3D)
	if aimed == null:
		return _paint(COLOR_ERR, tr("CON_ANCHORS_UNREGISTERED") % [what, (collider as Node).get_meta("grid_id")])
	if not (aimed is PlanetGrid):
		return _paint(COLOR_ERR, tr("CON_ANCHORS_DYNAMIC") % aimed.grid_id)

	var group: Array = []
	for grid: GridBase in GridManager.get_grid_group(aimed.grid_id):
		if grid is PlanetGrid:
			group.append(grid)

	var grids_data: Array = []
	var anchors: Array = []
	var blocks := 0
	var anchored := 0
	var probe_usec := 0
	var probe_ok := true
	for grid: PlanetGrid in group:
		grids_data.append(GridSplitAnalyzer.support_data(grid))
		var t0 := Time.get_ticks_usec()
		var probe: Dictionary = grid.compute_anchor_cells()
		probe_usec += Time.get_ticks_usec() - t0
		probe_ok = probe_ok and probe["ok"]
		var found: Dictionary = probe["cells"]
		anchors.append(found)
		blocks += grid.get_block_count()
		anchored += found.size()

	var falling := GridSplitAnalyzer.analyze_support(grids_data, anchors,
		GridManager.COLLAPSE_MIN_SPAN, GridManager.COLLAPSE_SPAN_PER_ANCHOR, probe_ok)
	var would_fall := 0
	for piece: Dictionary in falling:
		would_fall += int(piece["count"])

	var color := COLOR_OK if anchored > 0 and would_fall == 0 else COLOR_ERR
	var lines := PackedStringArray([
		tr("CON_ANCHORS_TITLE") % [aimed.grid_id, group.size(), blocks],
		"  " + tr("CON_ANCHORS_ANCHORED") % [anchored, probe_usec / 1000.0]
			+ ("" if probe_ok else " · " + tr("CON_ANCHORS_NO_TERRAIN_QUERY")),
		"  " + tr("CON_ANCHORS_WOULD_FALL") % [would_fall, GridManager.COLLAPSE_SPAN_PER_ANCHOR,
			GridManager.COLLAPSE_MIN_SPAN, PlanetGrid.ANCHOR_PROBE],
	])
	var out := _paint(color, "\n".join(lines))
	if anchored == 0 and probe_ok and not group.is_empty():
		out += "\n" + _paint(COLOR_MUTED, tr("CON_ANCHORS_SAMPLE") + "\n" + (group[0] as PlanetGrid).debug_anchor_sample())
	return out
