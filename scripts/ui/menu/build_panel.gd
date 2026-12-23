class_name BuildPanel
extends HBoxContainer

## Una categoría del menú de bloques con panel propio (BuildMenu._panels): naval, puertas, cercas, pozos,
## casas, calzadas y murallas. Aquí va lo común: la ficha con su título, las filas de medidas, las
## pestañas, los desplegables, lo que cuesta y el botón de abajo. Cada panel monta su ficha en
## _build_controls con las piezas de aquí, la pone al día en _refresh y hace lo suyo en _pick. Los que
## además enseñan la pieza en 3D heredan de BuildPreviewPanel. Ver docs/building.md.

var building_system: BuildingSystem
var inventory: Inventory

## La ficha, su columna (se desplaza si no cabe) y el pie, siempre a la vista: lo que falta y el botón.
var _inset: PanelContainer
var _controls: VBoxContainer
var _footer: VBoxContainer
var _types: Array[Button] = []
var _fields: Array[SpinBox] = []
var _field_labels: Array[Label] = []
var _cost: Label
var _reason: Label
var _use: Button
## Se están poniendo los valores en los controles: sus señales no son del jugador.
var _syncing := false
## Anchos en la escala base: el de la ficha y el de las casillas de medidas.
var _controls_width := 440.0
var _field_width := 180.0


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_syncing = true
	_build_ui()
	_syncing = false


## Su nombre (clave de traducción), en la ficha y en la lista de la izquierda del menú.
func title() -> String:
	return ""


## Su icono en la lista de la izquierda, o null.
func rail_icon() -> Texture2D:
	return null


func configure(bsys: BuildingSystem, inv: Inventory) -> void:
	building_system = bsys
	inventory = inv
	_load_current()
	_refresh()


func refresh() -> void:
	if building_system:
		_refresh()


func apply_scale(scale_factor: float) -> void:
	_controls.custom_minimum_size.x = _controls_width * scale_factor
	for field in _fields:
		field.custom_minimum_size.x = _field_width * scale_factor


func _build_ui() -> void:
	_inset = PanelContainer.new()
	_inset.theme_type_variation = &"Inset"
	add_child(_inset)
	var column := VBoxContainer.new()
	_inset.add_child(column)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	_controls = VBoxContainer.new()
	_controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_controls.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(_controls)
	_footer = VBoxContainer.new()
	column.add_child(_footer)
	_add_label(title(), &"CardTitle")
	_build_controls()


# --- Lo de cada panel -----------------------------------------------------------------------------

## Monta la ficha, debajo del título.
func _build_controls() -> void:
	pass


## Al abrirse, parte de lo que lleva ahora el martillo.
func _load_current() -> void:
	pass


## Pone la ficha y la vista al día con las medidas elegidas.
func _refresh() -> void:
	pass


## El botón de abajo.
func _pick() -> void:
	pass


# --- Piezas de la ficha ---------------------------------------------------------------------------

func _label(key: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = key
	label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


## Un texto debajo de lo que ya hay en la ficha.
func _add_label(key: String, variation: StringName) -> Label:
	var label := _label(key, variation)
	_controls.add_child(label)
	return label


## Pestañas en [box], una por nombre; al pulsar una llama a [on_pick] con su índice.
func _add_tabs(box: Container, names: Array, on_pick: Callable) -> void:
	var group := ButtonGroup.new()
	for index in names.size():
		var button := Button.new()
		button.text = names[index]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.theme_type_variation = &"TabButton"
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void: on_pick.call(index))
		box.add_child(button)
		_types.append(button)
	_controls.add_child(box)


func _press_tab(pressed: int) -> void:
	for index in _types.size():
		_types[index].set_pressed_no_signal(index == pressed)


## Dos columnas: el nombre de cada medida y su casilla.
func _add_fields_grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	_controls.add_child(grid)
	return grid


## El nombre de una fila de [row], que ocupa lo que deja la casilla.
func _add_row_label(row: Container, key: String) -> Label:
	var label := _label(key, &"StatLabel")
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return label


## Una medida en [row]: su nombre y su casilla. Al cambiarla el jugador llama a [on_change] con el valor.
func _add_field(row: Container, key: String, on_change: Callable) -> SpinBox:
	_field_labels.append(_add_row_label(row, key))
	var field := SpinBox.new()
	field.value_changed.connect(func(value: float) -> void:
		if not _syncing:
			on_change.call(value))
	row.add_child(field)
	_fields.append(field)
	return field


## Un desplegable en [box]. Al elegir el jugador llama a [on_pick] con el índice.
func _add_option(box: Container, items: Array, on_pick: Callable) -> OptionButton:
	var option := OptionButton.new()
	for item: String in items:
		option.add_item(item)
	option.item_selected.connect(func(index: int) -> void:
		if not _syncing:
			on_pick.call(index))
	box.add_child(option)
	return option


## El pie de la ficha, abajo del todo: el consejo (lo devuelve), lo que falta si [with_reason] y el botón.
func _add_footer(hint_key: String, use_key: String, with_reason := true) -> Label:
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_controls.add_child(spacer)
	var hint := _add_label(hint_key, &"HintLabel")
	if with_reason:
		_reason = _label("", &"WorseLabel")
		_footer.add_child(_reason)
	_use = Button.new()
	_use.theme_type_variation = &"AccentButton"
	_use.text = use_key
	_use.pressed.connect(_pick)
	_footer.add_child(_use)
	return hint


## Lo que cuesta [cost] (id de objeto → cantidad) con lo que se lleva, y lo que falta. [header], una
## línea por encima (ya traducida).
func _show_cost(cost: Dictionary, header := "", missing_key := "BUILD_MENU_MISSING") -> void:
	var lines: Array[String] = []
	if header != "":
		lines.append(header)
	for row: Array in BuildCost.rows(cost, inventory):
		lines.append(tr("SAIL_MATERIAL_LINE") % [row[0].get_display_name(), row[1], row[2]])
	_cost.text = tr("BUILD_MENU_FREE") if BuildingSystem.free_build else "\n".join(lines)
	var missing := BuildCost.missing(cost, inventory)
	_reason.text = tr(missing_key) % BuildCost.describe(missing)
	_reason.visible = inventory != null and not BuildingSystem.free_build and not missing.is_empty()
