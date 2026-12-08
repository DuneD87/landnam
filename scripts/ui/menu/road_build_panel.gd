class_name RoadBuildPanel
extends HBoxContainer

## Las calzadas del menú de bloques (B → Calzadas): el ancho, lo que es y cómo se hace. «Trazar la
## calzada» cierra el menú y empieza a trazarla punto a punto (RoadPlacer); luego se abre a picazos
## (Road). Gratis: el trabajo es el pico.
signal road_picked(width: float)

var building_system: BuildingSystem
var inventory: Inventory
var _width := Road.DEFAULT_WIDTH
var _field: SpinBox
var _summary: Label
var _controls: VBoxContainer


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_ui()


func configure(bsys: BuildingSystem, inv: Inventory) -> void:
	building_system = bsys
	inventory = inv
	_refresh()


func refresh() -> void:
	_refresh()


func apply_scale(scale_factor: float) -> void:
	_controls.custom_minimum_size.x = 560.0 * scale_factor
	_field.custom_minimum_size.x = 180.0 * scale_factor


func _build_ui() -> void:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"Inset"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(panel)
	_controls = VBoxContainer.new()
	panel.add_child(_controls)
	_controls.add_child(_label("ROAD_BUILD_TITLE", &"CardTitle"))
	_controls.add_child(_label("ROAD_DESCRIPTION", &"StatLabel"))
	_controls.add_child(HSeparator.new())
	var row := HBoxContainer.new()
	var label := _label("ROAD_WIDTH", &"StatLabel")
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	_field = SpinBox.new()
	_field.min_value = Road.WIDTH_LIMITS.x
	_field.max_value = Road.WIDTH_LIMITS.y
	_field.step = Road.WIDTH_STEP
	_field.suffix = "m"
	_field.value = _width
	_field.value_changed.connect(func(value: float) -> void:
		_width = value
		_refresh())
	row.add_child(_field)
	_controls.add_child(row)
	_summary = _label("", &"StatLabel")
	_controls.add_child(_summary)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_controls.add_child(spacer)
	_controls.add_child(_label("ROAD_BUILD_HINT", &"HintLabel"))
	var use := Button.new()
	use.theme_type_variation = &"AccentButton"
	use.text = "ROAD_BUILD_USE"
	use.pressed.connect(func() -> void: road_picked.emit(_width))
	_controls.add_child(use)


func _refresh() -> void:
	if _summary == null:
		return
	# Golpes de pico de piedra por cada 10 m en llano (el desbroce): en ladera, más.
	var flat := ceili(Road.PIECE * _width * Road.MIN_WORK / Road.HIT_VOLUME - 0.001) * roundi(10.0 / Road.PIECE)
	_summary.text = tr("ROAD_SUMMARY") % [ItemTrait.number(_width), flat, roundi(Road.MAX_GRADE * 100.0),
		roundi(Road.MAX_LENGTH)]


func _label(key: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = key
	label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
