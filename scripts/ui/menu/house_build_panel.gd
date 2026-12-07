class_name HouseBuildPanel
extends HBoxContainer

## La casa del menú de bloques (B → Casas), a medida como el pozo: el largo (X, a lo largo de la
## cumbrera) y el ancho (Z) por fuera de los muros, los pisos y las chimeneas (HouseDesign), con su vista
## (que se gira arrastrando), lo que mide y lo que cuesta. «Colocar la casa» cierra el menú y la pone a
## colocar como un blueprint (BlueprintPlacer, con la obra y la House).
signal house_picked(design: Dictionary)

const AXES := ["length", "width", "floors", "chimneys"]
const AXIS_LABELS := ["HOUSE_LENGTH", "HOUSE_WIDTH", "HOUSE_FLOORS", "HOUSE_CHIMNEYS"]

var building_system: BuildingSystem
var inventory: Inventory
var _design := {}
var _syncing := false
var _fields: Array[SpinBox] = []
var _summary: Label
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
var _pitch := 0.45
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
	_controls.add_child(_label("HOUSE_BUILD_TITLE", &"CardTitle"))
	_controls.add_child(_label("HOUSE_DESCRIPTION", &"StatLabel"))
	_controls.add_child(HSeparator.new())
	var fields := GridContainer.new()
	fields.columns = 2
	for axis in AXES.size():
		var label := _label(AXIS_LABELS[axis], &"StatLabel")
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fields.add_child(label)
		var field := SpinBox.new()
		# El ancho va de dos en dos: impar, para que la cumbrera caiga en una fila.
		field.step = 2.0 if AXES[axis] == "width" else 1.0
		field.rounded = true
		# Los pisos no tienen tope: las flechas llegan a FLOORS.y y se puede escribir más.
		field.allow_greater = AXES[axis] == "floors"
		if axis < 2:
			field.suffix = "m"
		field.value_changed.connect(func(value: float) -> void:
			if not _syncing:
				_design[AXES[axis]] = roundi(value)
				_refresh())
		fields.add_child(field)
		_fields.append(field)
	_controls.add_child(fields)
	_summary = _label("", &"StatLabel")
	_controls.add_child(_summary)
	_cost = _label("", &"ValueLabel")
	_controls.add_child(_cost)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_controls.add_child(spacer)
	_controls.add_child(_label("HOUSE_BUILD_HINT", &"HintLabel"))
	_reason = _label("", &"WorseLabel")
	_controls.add_child(_reason)
	_use = Button.new()
	_use.theme_type_variation = &"AccentButton"
	_use.text = "HOUSE_BUILD_USE"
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
	_design = HouseDesign.normalize(_design)
	_syncing = true
	var limits := [HouseDesign.LENGTH, Vector2i(HouseDesign.min_width(int(_design.floors)),
		mini(HouseDesign.WIDTH.y, int(_design.length))),
		HouseDesign.FLOORS, Vector2i(0, HouseDesign.max_chimneys(int(_design.length), int(_design.floors)))]
	for axis in AXES.size():
		var range_limits: Vector2i = limits[axis]
		_fields[axis].min_value = range_limits.x
		_fields[axis].max_value = range_limits.y
		_fields[axis].value = int(_design[AXES[axis]])
	_syncing = false

	var data := HouseDesign.blueprint(_design)
	var blocks := GridBlueprint.blocks_dict(data.grids[0])
	var materials := {}
	for info: Dictionary in blocks.values():
		var id: String = info.get("material_id", "")
		if not materials.has(id):
			var material := BlockDatabase.get_material_by_id(id)
			materials[id] = material.surface_material if material != null else null
	_mesh.mesh = ChunkMeshBuilder.build_mesh(blocks, HouseDesign.CELL, Transform3D.IDENTITY, materials)
	_mesh.position = -HouseDesign.outer_size(_design) * 0.5
	_summary.text = tr("HOUSE_SUMMARY") % [int(_design.length), int(_design.width), int(_design.floors),
		int(_design.chimneys), ItemTrait.number(HouseDesign.outer_size(_design).y)]
	var cost := HouseDesign.cost(_design)
	var lines: Array[String] = []
	for row: Array in BuildCost.rows(cost, inventory):
		lines.append(tr("SAIL_MATERIAL_LINE") % [row[0].get_display_name(), row[1], row[2]])
	_cost.text = tr("BUILD_MENU_FREE") if BuildingSystem.free_build else "\n".join(lines)
	var missing := BuildCost.missing(cost, inventory)
	_reason.text = tr("HOUSE_MISSING") % BuildCost.describe(missing)
	_reason.visible = inventory != null and not BuildingSystem.free_build and not missing.is_empty()
	_update_camera()


func _view_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_yaw -= event.relative.x * 0.008
		_pitch = clampf(_pitch + event.relative.y * 0.008, -1.45, 1.45)
		_update_camera()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom = maxf(0.4, _zoom - 0.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom = minf(2.0, _zoom + 0.1)
		_update_camera()


func _update_camera() -> void:
	_holder.basis = Basis(Vector3.RIGHT, _pitch) * Basis(Vector3.UP, _yaw)
	var dimensions := HouseDesign.outer_size(_design)
	var bounds: AABB = Transform3D(_holder.basis, Vector3.ZERO) * AABB(-dimensions * 0.5, dimensions)
	var aspect := maxf(0.1, _view.size.x / maxf(1.0, _view.size.y))
	_camera.size = maxf(bounds.size.y, bounds.size.x / aspect) * 1.15 * _zoom
	_camera.position.z = maxf(4.0, bounds.size.length() * 1.5)
	_camera.far = maxf(100.0, _camera.position.z * 3.0)
	_render()


func _render() -> void:
	if _viewport and DisplayServer.get_name() != "headless":
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _pick() -> void:
	house_picked.emit(_design.duplicate())


func _label(key: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = key
	label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
