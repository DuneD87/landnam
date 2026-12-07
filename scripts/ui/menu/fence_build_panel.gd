class_name FenceBuildPanel
extends HBoxContainer

## Las cercas del menú de bloques (B → Cercas): la cerca de postes y varas, que se pone poste a poste,
## y el portillo, que cambia un tramo de varas por una hoja que se abre. Una vista de muestra, lo que
## cuesta cada poste y cada tramo y lo que se lleva. «Construir» la deja en el martillo
## (BuildingSystem.pick_fence; la pone PlayerFencing).
signal piece_picked()

const KINDS: Array[StringName] = [&"fence", &"fence_gate"]

var building_system: BuildingSystem
var inventory: Inventory
var _kind := &"fence"
var _types: Array[Button] = []
var _description: Label
var _cost: Label
var _reason: Label
var _use: Button
var _viewport: SubViewport
var _view: SubViewportContainer
var _holder: Node3D
var _camera: Camera3D
var _controls: VBoxContainer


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
	if bsys.is_fence_mode():
		_kind = bsys.fence_kind
	_refresh()


func refresh() -> void:
	if building_system:
		_refresh()


func apply_scale(scale_factor: float) -> void:
	_controls.custom_minimum_size.x = 440.0 * scale_factor
	_view.custom_minimum_size = Vector2(300, 280) * scale_factor


func _build_ui() -> void:
	var visual := VBoxContainer.new()
	visual.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(visual)
	visual.add_child(_label("DOOR_PREVIEW", &"SectionLabel"))
	_view = SubViewportContainer.new()
	_view.stretch = true
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	visual.add_child(_view)
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"Inset"
	add_child(panel)
	_controls = VBoxContainer.new()
	panel.add_child(_controls)
	_controls.add_child(_label("FENCE_BUILD_TITLE", &"CardTitle"))
	var types := HBoxContainer.new()
	var group := ButtonGroup.new()
	for kind in KINDS:
		var button := Button.new()
		button.text = "FENCE_KIND_" + String(kind).to_upper()
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.theme_type_variation = &"TabButton"
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void:
			_kind = kind
			_refresh())
		types.add_child(button)
		_types.append(button)
	_controls.add_child(types)
	_description = _label("", &"StatLabel")
	_controls.add_child(_description)
	_controls.add_child(HSeparator.new())
	_cost = _label("", &"ValueLabel")
	_controls.add_child(_cost)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_controls.add_child(spacer)
	_controls.add_child(_label("FENCE_BUILD_HINT", &"HintLabel"))
	_reason = _label("", &"WorseLabel")
	_controls.add_child(_reason)
	_use = Button.new()
	_use.theme_type_variation = &"AccentButton"
	_use.text = "FENCE_BUILD_USE"
	_use.pressed.connect(_pick)
	_controls.add_child(_use)


## La muestra: tres postes, un tramo de varas y un portillo entreabierto.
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
	_holder.basis = Basis(Vector3.RIGHT, 0.3) * Basis(Vector3.UP, 0.45)
	stage.add_child(_holder)
	var span := 2.4
	var builder := ProcMesh.Builder.new()
	var feet := [Vector3(-span, 0.0, 0.0), Vector3(0.0, 0.0, 0.0), Vector3(span, 0.0, 0.0)]
	for i in feet.size():
		FenceMesh.post(builder, feet[i], Vector3.UP, i + 1)
	FenceMesh.rails(builder, feet[0], Vector3.UP, feet[1], Vector3.UP)
	var mesh := MeshInstance3D.new()
	mesh.mesh = FenceMesh.commit(builder)
	mesh.position = Vector3(0.0, -FenceMesh.POST_HEIGHT * 0.5, 0.0)
	_holder.add_child(mesh)
	var leaf := ProcMesh.Builder.new()
	FenceMesh.gate_leaf(leaf, FenceMesh.gate_length(feet[1], feet[2]))
	var gate := MeshInstance3D.new()
	gate.mesh = FenceMesh.commit(leaf)
	gate.position = mesh.position + Vector3(FenceMesh.POST_RADIUS.x, 0.0, 0.0)
	gate.rotation.y = deg_to_rad(35.0)
	_holder.add_child(gate)
	_camera = IconStudio.make_camera(4.0)
	stage.add_child(_camera)
	_camera.current = true
	_camera.size = span * 2.6
	_camera.position.z = 10.0
	_camera.far = 40.0


func _refresh() -> void:
	for i in _types.size():
		_types[i].set_pressed_no_signal(KINDS[i] == _kind)
	var gate := _kind == &"fence_gate"
	_description.text = "FENCE_GATE_DESCRIPTION" if gate else "FENCE_DESCRIPTION"
	var lines: Array[String] = []
	var cost: Dictionary
	if gate:
		cost = FenceMesh.GATE_COST
		lines.append(tr("FENCE_COST_GATE"))
	else:
		cost = FenceMesh.add_cost(FenceMesh.POST_COST, FenceMesh.RAIL_COST)
		lines.append(tr("FENCE_COST_SPAN"))
	for row: Array in BuildCost.rows(cost, inventory):
		lines.append(tr("SAIL_MATERIAL_LINE") % [row[0].get_display_name(), row[1], row[2]])
	_cost.text = tr("BUILD_MENU_FREE") if BuildingSystem.free_build else "\n".join(lines)
	var missing := BuildCost.missing(cost, inventory)
	_reason.text = tr("BUILD_MENU_MISSING") % BuildCost.describe(missing)
	_reason.visible = inventory != null and not BuildingSystem.free_build and not missing.is_empty()
	_render()


func _render() -> void:
	if _viewport and DisplayServer.get_name() != "headless":
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _pick() -> void:
	building_system.pick_fence(_kind)
	piece_picked.emit()


func _label(key: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = key
	label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
