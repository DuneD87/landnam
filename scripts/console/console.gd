extends CanvasLayer

## Consola de depuración (autoload): una capa con salida y entrada, abrible con "toggle_console".
## Aquí están la ventana, el historial, la lectura de la línea y el autocompletado; los comandos son
## ConsoleCommand autodescriptivos repartidos por temas (ConsoleCommandGroup, en commands/), así /help y
## el autocompletado se generan solos.
## Los comandos y sus argumentos son en inglés en todos los idiomas; su ayuda (claves CON_HELP_*) y
## lo que contestan (CON_*) salen de localization/translations.csv.

const MAX_HISTORY := 50
## Tope de ejecuciones al desplegar un patrón con Enter (que `give *` no entierre al jugador).
const MAX_EXPANSION := 64

var _groups: Array[ConsoleCommandGroup] = []
var _commands: Dictionary = {}          # name:String -> ConsoleCommand
var _history: Array[String] = []        # comandos introducidos (para ↑/↓)
var _history_index: int = -1

var _output: RichTextLabel
var _input_field: LineEdit
var _is_open: bool = false

var _prev_mouse_mode := Input.MOUSE_MODE_CAPTURED
var _prev_input_enabled: bool = false


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_register_commands()
	# Diferido: el autoload Settings, que pone el idioma elegido, arranca después que este.
	(func() -> void: write(_muted(tr("CON_READY")))).call_deferred()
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
		if _groups.any(func(group: ConsoleCommandGroup) -> bool: return group.blocks_console()):
			get_viewport().set_input_as_handled()
			return
		toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	_set_visible(not _is_open)


func is_open() -> bool:
	return _is_open


func close() -> void:
	_set_visible(false)


func _set_visible(open: bool) -> void:
	_is_open = open
	visible = open
	if open:
		_prev_mouse_mode = Input.get_mouse_mode()
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		var player := GameManager.player
		if player != null:
			_prev_input_enabled = player.input_enabled
			player.input_enabled = false
		_input_field.clear()
		_input_field.grab_focus()
		_history_index = _history.size()
	else:
		Input.set_mouse_mode(_prev_mouse_mode)
		var player := GameManager.player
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

	write(_muted("> " + line))
	_run(line)


func _run(line: String) -> void:
	var parts := _tokenize(line)
	if parts.is_empty():
		return
	var cmd_name := parts[0].to_lower()
	var args := parts.slice(1)

	var cmd := find_command(cmd_name)
	if cmd == null:
		_err(tr("CON_UNKNOWN_COMMAND") % cmd_name)
		return
	if args.size() < cmd.min_args:
		_err(tr("CON_USAGE") % cmd.usage)
		return
	if cmd.expander.is_valid():
		for i in args.size():
			if ConsolePattern.is_pattern(args[i]):
				_run_expanded(cmd, args, i)
				return

	var result: Variant = cmd.callable.call(PackedStringArray(args))
	if result is String and not result.is_empty():
		write(result)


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
	var matches: Variant = ConsolePattern.matches(pattern, cmd.expander.call())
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
			write(result)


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
		options = command_names()
	else:
		cmd = find_command(parts[0])
		if cmd == null or not cmd.completer.is_valid():
			return
		prefix = "" if line.ends_with(" ") else parts[parts.size() - 1]
		options = cmd.completer.call()
	var head := line.substr(0, line.rfind(prefix)) if prefix != "" else line

	if ConsolePattern.is_pattern(prefix):
		var found: Variant = ConsolePattern.matches(prefix, options)
		if found == null:
			_err(tr("CON_PATTERN_BAD_REGEX") % prefix)
		elif found.is_empty():
			write(_muted(tr("CON_NO_MATCHES")))
		elif found.size() == 1:
			_set_line(head + str(found[0]) + " ")
		else:
			var key := "CON_PATTERN_LIST_ENTER" if cmd != null and cmd.expander.is_valid() else "CON_PATTERN_LIST"
			write(ConsoleCommandGroup.paint(ConsoleCommandGroup.COLOR_INFO, tr(key) % found.size()) + " " + _muted(" ".join(found)))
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
	write(_muted("(%d) %s" % [matches.size(), " ".join(matches)]))


func _set_line(text: String) -> void:
	_input_field.text = text
	_input_field.caret_column = text.length()


static func _common_prefix(words: Array) -> String:
	var common: String = words[0]
	for w: String in words:
		while not w.begins_with(common):
			common = common.left(-1)
	return common


func clear() -> void:
	_output.clear()


## Escribe [text] (BBCode) en la salida.
func write(text: String) -> void:
	_output.append_text(text + "\n")


func _err(text: String) -> void:
	write(ConsoleCommandGroup.paint(ConsoleCommandGroup.COLOR_ERR, text))


func _info(text: String) -> void:
	write(ConsoleCommandGroup.paint(ConsoleCommandGroup.COLOR_INFO, text))


static func _muted(text: String) -> String:
	return ConsoleCommandGroup.paint(ConsoleCommandGroup.COLOR_MUTED, text)


## Los grupos de comandos, por temas.
func _register_commands() -> void:
	for script: GDScript in [HelpCommands, SaveCommands, WorldCommands, TravelCommands, SettlementCommands,
			CreatureCommands, MonsterCommands, PlayerCommands, CombatCommands, BuildingCommands, WaterCommands,
			RenderCommands]:
		var group: ConsoleCommandGroup = script.new(self)
		add_child(group)
		_groups.append(group)
		for command in group.commands:
			_commands[command.name] = command


func command_names() -> PackedStringArray:
	return PackedStringArray(_commands.keys())


## El comando [command] (sin distinguir mayúsculas), o null.
func find_command(command: String) -> ConsoleCommand:
	return _commands.get(command.to_lower())


## Lo que contesta [command] a [args], sin escribirlo.
func ask(command: String, args: Array = []) -> String:
	return find_command(command).callable.call(PackedStringArray(args))


## El grupo que lleva [command].
func group_of(command: String) -> ConsoleCommandGroup:
	return find_command(command).callable.get_object() as ConsoleCommandGroup
