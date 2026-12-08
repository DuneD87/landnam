class_name WallBuildPanel
extends HBoxContainer

## Las murallas del menú de bloques (B → Murallas): el alto y el grueso del muro, las torres (redondas o
## cuadradas, su medida, los pisos que suben sobre el adarve y si acaban en almenas o en paja) y el
## portón (ancho y alto del paso), con la vista de una muestra (una torre, un lienzo, el portón y otro
## lienzo; se gira arrastrando) y lo que cuesta. «Trazar la muralla» cierra el menú y empieza a trazarla
## punto a punto (WallPlacer); luego se abre su terreno a pico y se levantan sus obras con el martillo.
signal wall_picked(design: Dictionary)

const AXES := ["floors", "thickness", "tower_size", "tower_above", "gate_width", "gate_height"]
const AXIS_LABELS := ["WALL_HEIGHT", "WALL_THICKNESS", "WALL_TOWER_SIZE", "WALL_TOWER_ABOVE", "WALL_GATE_WIDTH",
	"WALL_GATE_HEIGHT"]

var building_system: BuildingSystem
var inventory: Inventory
var _design := WallDesign.normalize({})
var _syncing := false
var _fields: Array[SpinBox] = []
var _field_labels: Array[Label] = []
var _shape: OptionButton
var _top: OptionButton
var _summary: Label
var _controls: VBoxContainer
var _viewport: SubViewport
var _view: SubViewportContainer
var _holder: Node3D
var _meshes: Array[MeshInstance3D] = []
var _camera: Camera3D
var _bounds := AABB()
var _yaw := 0.7
var _pitch := 0.4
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
	_controls.custom_minimum_size.x = 460.0 * scale_factor
	_view.custom_minimum_size = Vector2(300, 280) * scale_factor
	for field in _fields:
		field.custom_minimum_size.x = 170.0 * scale_factor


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
	_controls.add_child(_label("WALL_BUILD_TITLE", &"CardTitle"))
	_controls.add_child(_label("WALL_DESCRIPTION", &"StatLabel"))
	_controls.add_child(HSeparator.new())
	var fields := GridContainer.new()
	fields.columns = 2
	for axis in AXES.size():
		if AXES[axis] == "tower_size":
			_shape = _option(fields, "WALL_TOWER_SHAPE", ["WALL_TOWER_ROUND", "WALL_TOWER_SQUARE"], func(index: int) -> void:
				_design.tower_shape = WallDesign.TOWER_SHAPES[index]
				_design.tower_size = (WallDesign.TOWER_SIZE[_design.tower_shape] as Vector2i).x
				_refresh())
		var label := _label(AXIS_LABELS[axis], &"StatLabel")
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fields.add_child(label)
		_field_labels.append(label)
		var field := SpinBox.new()
		field.step = 2.0 if AXES[axis] in ["tower_size", "gate_width"] else 1.0
		field.rounded = true
		if AXES[axis] in ["thickness", "tower_size", "gate_width", "gate_height"]:
			field.suffix = "m"
		field.value_changed.connect(func(value: float) -> void:
			if not _syncing:
				_design[AXES[axis]] = roundi(value)
				_refresh())
		fields.add_child(field)
		_fields.append(field)
		if AXES[axis] == "tower_above":
			var tops: Array[String] = []
			for top: String in HouseDesign.TOPS:
				tops.append("HOUSE_TOP_" + top.to_upper())
			_top = _option(fields, "HOUSE_TOP", tops, func(index: int) -> void:
				_design.tower_top = HouseDesign.TOPS[index]
				_refresh())
	_controls.add_child(fields)
	_summary = _label("", &"StatLabel")
	_controls.add_child(_summary)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_controls.add_child(spacer)
	_controls.add_child(_label("WALL_BUILD_HINT", &"HintLabel"))
	var use := Button.new()
	use.theme_type_variation = &"AccentButton"
	use.text = "WALL_BUILD_USE"
	use.pressed.connect(func() -> void: wall_picked.emit(_design.duplicate()))
	_controls.add_child(use)


## Una fila con un desplegable de [items] en [fields].
func _option(fields: GridContainer, key: String, items: Array, on_pick: Callable) -> OptionButton:
	var label := _label(key, &"StatLabel")
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields.add_child(label)
	var option := OptionButton.new()
	for item: String in items:
		option.add_item(item)
	option.item_selected.connect(func(index: int) -> void:
		if not _syncing:
			on_pick.call(index))
	fields.add_child(option)
	return option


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
	_camera = IconStudio.make_camera(4.0)
	stage.add_child(_camera)
	_camera.current = true


func _refresh() -> void:
	_design = WallDesign.normalize(_design)
	_syncing = true
	_shape.selected = WallDesign.TOWER_SHAPES.find(str(_design.tower_shape))
	_top.selected = HouseDesign.TOPS.find(str(_design.tower_top))
	for axis in AXES.size():
		var key: String = AXES[axis]
		var bounds := WallDesign.limit(_design, key)
		_fields[axis].min_value = bounds.x
		_fields[axis].max_value = maxi(bounds.x, bounds.y)
		_fields[axis].value = int(_design[key])
		if key == "floors":
			_fields[axis].suffix = "× %d m" % WallDesign.STOREY
		elif key == "tower_size":
			_field_labels[axis].text = "WALL_TOWER_DIAMETER" if str(_design.tower_shape) == "round" else "WALL_TOWER_SIDE"
	_syncing = false

	for mesh in _meshes:
		mesh.queue_free()
	_meshes.clear()
	_bounds = AABB()
	var first := true
	for part: Array in WallDesign.sample(_design):
		var data: Dictionary = part[0]
		var blocks := GridBlueprint.blocks_dict(data.grids[0])
		var materials := {}
		for info: Dictionary in blocks.values():
			var id: String = info.get("material_id", "")
			if not materials.has(id):
				var material := BlockDatabase.get_material_by_id(id)
				materials[id] = material.surface_material if material != null else null
		var instance := MeshInstance3D.new()
		instance.mesh = ChunkMeshBuilder.build_mesh(blocks, WallDesign.CELL, Transform3D.IDENTITY, materials)
		instance.position = part[1]
		_holder.add_child(instance)
		_meshes.append(instance)
		var size := GridBlueprint.get_size(data)
		var box := AABB(part[1], size)
		_bounds = box if first else _bounds.merge(box)
		first = false
	for mesh in _meshes:
		mesh.position -= _bounds.get_center()

	var run_stones := roundi(int(_design.thickness) * (WallDesign.height(_design) + 1) + WallDesign.PARAPET_PER_M) * 10
	_summary.text = tr("WALL_SUMMARY") % [WallDesign.height(_design), int(_design.thickness), run_stones,
		WallDesign._tower_stones(_design), int(_design.floors) + int(_design.tower_above),
		WallDesign._gate_stones(_design)]
	_update_camera()


func _view_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_yaw -= event.relative.x * 0.008
		_pitch = clampf(_pitch + event.relative.y * 0.008, -1.45, 1.45)
		_update_camera()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom = maxf(0.3, _zoom - 0.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom = minf(2.0, _zoom + 0.1)
		_update_camera()


func _update_camera() -> void:
	_holder.basis = Basis(Vector3.RIGHT, _pitch) * Basis(Vector3.UP, _yaw)
	var size := _bounds.size
	var bounds: AABB = Transform3D(_holder.basis, Vector3.ZERO) * AABB(-size * 0.5, size)
	var aspect := maxf(0.1, _view.size.x / maxf(1.0, _view.size.y))
	_camera.size = maxf(bounds.size.y, bounds.size.x / aspect) * 1.1 * _zoom
	_camera.position.z = maxf(4.0, bounds.size.length() * 1.5)
	_camera.far = maxf(100.0, _camera.position.z * 3.0)
	_render()


func _render() -> void:
	if _viewport and DisplayServer.get_name() != "headless":
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _label(key: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = key
	label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
