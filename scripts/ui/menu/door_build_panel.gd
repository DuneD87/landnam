class_name DoorBuildPanel
extends BuildPreviewPanel

## Puertas y trampillas de madera del menú de bloques, a medida como la vela: el ancho y el alto del
## hueco que cierran, en bloques (DoorDesign), con su vista (DoorMesh, que se gira arrastrando) y lo
## que cuestan al tamaño de celda de ahora. «Construir» la deja en el martillo
## (BuildingSystem.pick_door).
signal piece_picked()

const AXES := ["width", "height"]

var _kind := DoorDesign.DOOR
## Las medidas de cada una, para no perderlas al cambiar de pestaña.
var _designs := {}
var _description: Label
var _summary: Label


func _init() -> void:
	_yaw = 0.5
	_pitch = 0.25


func title() -> String:
	return "DOOR_BUILD_TITLE"


func rail_icon() -> Texture2D:
	return ItemCatalog.get_item(DoorDesign.DOOR).icon


func _build_controls() -> void:
	var names := DoorDesign.KINDS.map(func(kind: StringName) -> String: return ItemCatalog.get_item(kind).display_name)
	_add_tabs(HBoxContainer.new(), names, func(index: int) -> void:
		_kind = DoorDesign.KINDS[index]
		_refresh())
	_description = _add_label("", &"StatLabel")
	_controls.add_child(HSeparator.new())
	var grid := _add_fields_grid()
	for axis in AXES.size():
		var field := _add_field(grid, "", func(value: float) -> void:
			_designs[_kind][AXES[axis]] = roundi(value)
			_refresh())
		field.rounded = true
		field.min_value = DoorDesign.MIN_SIZE[axis]
		field.max_value = DoorDesign.MAX_SIZE[axis]
		field.suffix = tr("DOOR_BLOCKS")
	_summary = _add_label("", &"StatLabel")
	_cost = _add_label("", &"ValueLabel")
	_add_footer("DOOR_BUILD_HINT", "")


func _load_current() -> void:
	for kind in DoorDesign.KINDS:
		if not _designs.has(kind):
			_designs[kind] = DoorDesign.normalize({}, kind)
	if building_system.is_door_mode():
		_kind = building_system.selected_placeable.id
		_designs[_kind] = DoorDesign.normalize(building_system.door_design, _kind)


func _refresh() -> void:
	_syncing = true
	var door := _kind == DoorDesign.DOOR
	var design: Dictionary = DoorDesign.normalize(_designs.get(_kind, {}), _kind)
	_designs[_kind] = design
	var size := DoorDesign.cells(design)
	_press_tab(DoorDesign.KINDS.find(_kind))
	_field_labels[0].text = "DOOR_WIDTH"
	_field_labels[1].text = "DOOR_HEIGHT" if door else "DOOR_LENGTH"
	_fields[0].value = size.x
	_fields[1].value = size.y
	_description.text = "DOOR_DESCRIPTION" if door else "TRAPDOOR_DESCRIPTION"
	_use.text = "DOOR_BUILD_USE" if door else "TRAPDOOR_BUILD_USE"
	_syncing = false

	var cell := building_system.cell_size
	_mesh.mesh = DoorMesh.make(size)
	_mesh.scale = Vector3.ONE * cell
	_mesh.position = Vector3(0.0, -size.y * cell * 0.5, 0.0)
	_summary.text = tr("DOOR_SUMMARY") % [ItemTrait.number(size.x * cell), ItemTrait.number(size.y * cell),
		ItemTrait.number(cell)]
	_show_cost(DoorDesign.cost(design, cell), "", "BUILD_MENU_GHOST")
	_update_camera()


func _model_size() -> Vector3:
	var size := DoorDesign.cells(_designs.get(_kind, {}))
	return Vector3(size.x, size.y, 0.2) * building_system.cell_size


func _pick() -> void:
	building_system.pick_door(_kind, _designs[_kind])
	piece_picked.emit()
