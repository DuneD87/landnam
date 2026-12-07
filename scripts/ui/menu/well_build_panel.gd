class_name WellBuildPanel
extends HBoxContainer

## El pozo del menú de bloques (B → Pozos), a medida como las puertas: la boca (ancho X y largo Z) y el
## alto del brocal (Y), en bloques del tamaño de celda de ahora (WellDesign), con su vista (que se gira
## arrastrando), lo que mide, el agua que dará y lo que cuesta el brocal. «Colocar el pozo» cierra el
## menú y lo pone a colocar como un blueprint (BlueprintPlacer, con la obra del brocal y el Well).
signal well_picked(design: Dictionary, cell: float)

const AXES := ["width", "length", "height"]
const AXIS_LABELS := ["WELL_WIDTH", "WELL_LENGTH", "WELL_HEIGHT"]

var building_system: BuildingSystem
var inventory: Inventory
var _design := {}
## El tamaño de celda con el que se midió _design: al cambiarlo se guardan los metros.
var _cell := 0.0
var _syncing := false
var _fields: Array[SpinBox] = []
var _summary: Label
var _water: Label
var _cost: Label
var _reason: Label
var _use: Button
var _viewport: SubViewport
var _view: SubViewportContainer
var _holder: Node3D
var _mesh: MeshInstance3D
var _camera: Camera3D
var _controls: VBoxContainer
var _yaw := 0.6
var _pitch := 0.55
var _zoom := 1.0


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_ui()
	_build_stage()
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			_render())


func configure(bsys: BuildingSystem, inv: Inventory) -> void:
	building_system = bsys
	inventory = inv
	_refresh()


func refresh() -> void:
	if building_system:
		_refresh()


func apply_scale(scale_factor: float) -> void:
	_controls.custom_minimum_size.x = 440.0 * scale_factor
	_view.custom_minimum_size = Vector2(300, 280) * scale_factor
	for field in _fields:
		field.custom_minimum_size.x = 180.0 * scale_factor


func _build_ui() -> void:
	var visual := VBoxContainer.new()
	visual.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(visual)
	visual.add_child(_label("DOOR_PREVIEW", &"SectionLabel"))
	_view = SubViewportContainer.new()
	_view.stretch = true
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.gui_input.connect(_view_input)
	_view.resized.connect(func() -> void:
		if building_system:
			_update_camera())
	visual.add_child(_view)
	var orbit_hint := _label("NAVAL_ORBIT_HINT", &"HintLabel")
	orbit_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	visual.add_child(orbit_hint)
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"Inset"
	add_child(panel)
	_controls = VBoxContainer.new()
	panel.add_child(_controls)
	_controls.add_child(_label("WELL_BUILD_TITLE", &"CardTitle"))
	_controls.add_child(_label("WELL_DESCRIPTION", &"StatLabel"))
	_controls.add_child(HSeparator.new())
	var fields := GridContainer.new()
	fields.columns = 2
	for axis in AXES.size():
		var label := _label(AXIS_LABELS[axis], &"StatLabel")
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fields.add_child(label)
		var field := SpinBox.new()
		field.step = 1.0
		field.rounded = true
		field.suffix = tr("DOOR_BLOCKS")
		field.value_changed.connect(func(value: float) -> void:
			if not _syncing:
				_design[AXES[axis]] = roundi(value)
				_refresh())
		fields.add_child(field)
		_fields.append(field)
	_controls.add_child(fields)
	_summary = _label("", &"StatLabel")
	_controls.add_child(_summary)
	_water = _label("", &"StatLabel")
	_controls.add_child(_water)
	_cost = _label("", &"ValueLabel")
	_controls.add_child(_cost)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_controls.add_child(spacer)
	_controls.add_child(_label("WELL_BUILD_HINT", &"HintLabel"))
	_reason = _label("", &"WorseLabel")
	_controls.add_child(_reason)
	_use = Button.new()
	_use.theme_type_variation = &"AccentButton"
	_use.text = "WELL_BUILD_USE"
	_use.pressed.connect(_pick)
	_controls.add_child(_use)


func _build_stage() -> void:
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.size = Vector2i(640, 640)
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.add_child(_viewport)
	var stage := Node3D.new()
	_viewport.add_child(stage)
	IconStudio.light(stage, IconStudio.BLOCK_EXPOSURE, IconStudio.BLOCK_FILL)
	_holder = Node3D.new()
	stage.add_child(_holder)
	_mesh = MeshInstance3D.new()
	_holder.add_child(_mesh)
	_camera = IconStudio.make_camera(4.0)
	stage.add_child(_camera)
	_camera.current = true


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
	var blocks := GridBlueprint.blocks_dict(data.grids[0])
	var material := BlockDatabase.get_material_by_id(WellDesign.MATERIAL)
	var materials := {WellDesign.MATERIAL: material.surface_material} if material != null else {}
	_mesh.mesh = ChunkMeshBuilder.build_mesh(blocks, cell, Transform3D.IDENTITY, materials)
	var outer := Vector3(WellDesign.outer_cells(_design)) * cell
	_mesh.position = -outer * 0.5
	var mouth := WellDesign.inner_size(_design, cell)
	_summary.text = tr("WELL_SUMMARY") % [ItemTrait.number(mouth.x), ItemTrait.number(mouth.y),
		ItemTrait.number(int(_design.height) * cell), ItemTrait.number(cell)]
	_water.text = tr("WELL_WATER_INFO") % [roundi(mouth.x * mouth.y * Well.SIPS_PER_M2), roundi(Well.PASSIVE_HOURS)]
	var cost := WellDesign.cost(_design, cell)
	var lines: Array[String] = []
	for row: Array in BuildCost.rows(cost, inventory):
		lines.append(tr("SAIL_MATERIAL_LINE") % [row[0].get_display_name(), row[1], row[2]])
	_cost.text = tr("BUILD_MENU_FREE") if BuildingSystem.free_build else "\n".join(lines)
	var missing := BuildCost.missing(cost, inventory)
	_reason.text = tr("WELL_MISSING") % BuildCost.describe(missing)
	_reason.visible = inventory != null and not BuildingSystem.free_build and not missing.is_empty()
	_update_camera()


func _view_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_yaw -= event.relative.x * 0.008
		_pitch = clampf(_pitch + event.relative.y * 0.008, -1.45, 1.45)
		_update_camera()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom = maxf(0.5, _zoom - 0.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom = minf(2.0, _zoom + 0.1)
		_update_camera()


func _update_camera() -> void:
	_holder.basis = Basis(Vector3.RIGHT, _pitch) * Basis(Vector3.UP, _yaw)
	var dimensions := Vector3(WellDesign.outer_cells(_design)) * building_system.cell_size
	var bounds: AABB = Transform3D(_holder.basis, Vector3.ZERO) * AABB(-dimensions * 0.5, dimensions)
	var aspect := maxf(0.1, _view.size.x / maxf(1.0, _view.size.y))
	_camera.size = maxf(bounds.size.y, bounds.size.x / aspect) * 1.25 * _zoom
	_camera.position.z = maxf(4.0, bounds.size.length() * 1.5)
	_camera.far = maxf(100.0, _camera.position.z * 3.0)
	_render()


func _render() -> void:
	if _viewport and DisplayServer.get_name() != "headless":
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _pick() -> void:
	well_picked.emit(_design.duplicate(), building_system.cell_size)


func _label(key: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = key
	label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
