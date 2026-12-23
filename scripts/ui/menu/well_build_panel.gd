class_name WellBuildPanel
extends BuildPreviewPanel

## El pozo del menú de bloques (B → Pozos), a medida como las puertas: la boca (ancho X y largo Z) y el
## alto del brocal (Y), en bloques del tamaño de celda de ahora (WellDesign), con su vista (que se gira
## arrastrando), lo que mide, el agua que dará y lo que cuesta el brocal. «Colocar el pozo» cierra el
## menú y lo pone a colocar como un blueprint (BlueprintPlacer, con la obra del brocal y el Well).
signal well_picked(design: Dictionary, cell: float)

const AXES := ["width", "length", "height"]
const AXIS_LABELS := ["WELL_WIDTH", "WELL_LENGTH", "WELL_HEIGHT"]

var _design := {}
## El tamaño de celda con el que se midió _design: al cambiarlo se guardan los metros.
var _cell := 0.0
var _summary: Label
var _water: Label


func _init() -> void:
	_pitch = 0.55


func title() -> String:
	return "WELL_BUILD_TITLE"


func _build_controls() -> void:
	_add_label("WELL_DESCRIPTION", &"StatLabel")
	_controls.add_child(HSeparator.new())
	var grid := _add_fields_grid()
	for axis in AXES.size():
		var field := _add_field(grid, AXIS_LABELS[axis], func(value: float) -> void:
			_design[AXES[axis]] = roundi(value)
			_refresh())
		field.rounded = true
		field.suffix = tr("DOOR_BLOCKS")
	_summary = _add_label("", &"StatLabel")
	_water = _add_label("", &"StatLabel")
	_cost = _add_label("", &"ValueLabel")
	_add_footer("WELL_BUILD_HINT", "WELL_BUILD_USE")


func _refresh() -> void:
	var cell := building_system.cell_size
	if _cell > 0.0 and not is_equal_approx(_cell, cell):
		# Otro tamaño de celda: las mismas medidas en metros, en lo que quepa.
		for axis: String in AXES:
			if _design.has(axis):
				_design[axis] = roundi(int(_design[axis]) * _cell / cell)
	_cell = cell
	_design = WellDesign.normalize(_design, cell)
	_syncing = true
	var inner := WellDesign.inner_limits(cell)
	var tall := WellDesign.height_limits(cell)
	for axis in AXES.size():
		var limits := tall if axis == 2 else inner
		_fields[axis].min_value = limits.x
		_fields[axis].max_value = limits.y
		_fields[axis].value = int(_design[AXES[axis]])
	_syncing = false

	var data := WellDesign.blueprint(_design, cell)
	_mesh.mesh = _block_mesh(GridBlueprint.blocks_dict(data.grids[0]), cell)
	_mesh.position = -_model_size() * 0.5
	var mouth := WellDesign.inner_size(_design, cell)
	_summary.text = tr("WELL_SUMMARY") % [ItemTrait.number(mouth.x), ItemTrait.number(mouth.y),
		ItemTrait.number(int(_design.height) * cell), ItemTrait.number(cell)]
	_water.text = tr("WELL_WATER_INFO") % [roundi(mouth.x * mouth.y * Well.SIPS_PER_M2), roundi(Well.PASSIVE_HOURS)]
	_show_cost(WellDesign.cost(_design, cell), "", "WELL_MISSING")
	_update_camera()


func _model_size() -> Vector3:
	return Vector3(WellDesign.outer_cells(_design)) * building_system.cell_size


func _pick() -> void:
	well_picked.emit(_design.duplicate(), building_system.cell_size)
