class_name NavalBuildPanel
extends BuildPreviewPanel

## Editor del catálogo naval del martillo. La vista usa el mismo mallador que la partida.
signal piece_picked()
const SAIL_KIND := 3

var _kind := NavalPiece.Kind.BOW
var _size := NavalPiece.DEFAULT_SIZE
var _profile := NavalPiece.Profile.ROUND
var _blocks: Dictionary = {}
var _sail_design: Dictionary = SailDesign.DEFAULT.duplicate()
var _sail: HideSailVisual
var _description: Label
var _join_hint: Label
var _profile_option: OptionButton
var _profile_label: Label
var _summary: Label


func _init() -> void:
	_yaw = 0.65
	_pitch = 0.55
	_pitch_min = -0.8


func title() -> String:
	return "NAVAL_TITLE"


func _build_controls() -> void:
	var tabs := GridContainer.new()
	tabs.columns = 2
	var names: Array = NavalPiece.NAME_KEYS.duplicate()
	names.append("SAIL_BUILD_TAB")
	_add_tabs(tabs, names, func(index: int) -> void:
		_kind = index
		_refresh())
	_description = _add_label("NAVAL_DESCRIPTION", &"StatLabel")
	_controls.add_child(HSeparator.new())
	var grid := _add_fields_grid()
	for axis in 3:
		_add_field(grid, "", func(value: float) -> void:
			if _kind == SAIL_KIND:
				_sail_design[SailDesign.KEYS[axis]] = value
			else:
				_size[axis] = roundi(value / building_system.cell_size)
			_refresh()).suffix = "m"
	_profile_label = _add_row_label(grid, "NAVAL_PROFILE")
	_profile_option = _add_option(grid, ["NAVAL_PROFILE_STRAIGHT", "NAVAL_PROFILE_ROUND"], func(index: int) -> void:
		_profile = index
		_refresh())
	_summary = _add_label("", &"StatLabel")
	_cost = _add_label("", &"ValueLabel")
	_join_hint = _add_footer("NAVAL_JOIN_HINT", "NAVAL_USE")


func _build_model() -> void:
	super()
	_sail = HideSailVisual.new()
	_holder.add_child(_sail)
	_sail.hide()


func _load_current() -> void:
	_kind = SAIL_KIND if building_system.is_sail_mode() else building_system.naval_kind if building_system.is_naval_mode() \
		else NavalPiece.Kind.BOW
	_size = building_system.naval_size
	_profile = building_system.naval_profile
	_sail_design = building_system.sail_design.duplicate(true)


func _refresh() -> void:
	_syncing = true
	var cell := building_system.cell_size
	var sail_mode := _kind == SAIL_KIND
	_sail_design = SailDesign.normalize(_sail_design)
	for axis in 3:
		_field_labels[axis].text = ["SAIL_WIDTH", "SAIL_HEIGHT", "SAIL_MAST_HEIGHT"][axis] if sail_mode else ["NAVAL_WIDTH", "NAVAL_HEIGHT", "NAVAL_LENGTH"][axis]
		_fields[axis].min_value = SailDesign.MIN_SIZE[axis] if sail_mode else NavalPiece.MIN_SIZE[axis] * cell
		_fields[axis].max_value = SailDesign.MAX_SIZE[axis] if sail_mode else NavalPiece.MAX_SIZE[axis] * cell
		# Una precisión de centésimas muestra 0,25/0,75 enteros; las flechas conservan el paso naval.
		_fields[axis].step = 0.01
		_fields[axis].custom_arrow_step = SailDesign.STEP if sail_mode else cell
		_fields[axis].value = _sail_design[SailDesign.KEYS[axis]] if sail_mode else _size[axis] * cell
	_press_tab(_kind)
	_profile_option.select(_profile)
	_profile_label.visible = _kind == NavalPiece.Kind.BOW
	_profile_option.visible = _kind == NavalPiece.Kind.BOW
	_description.text = "SAIL_BUILD_DESCRIPTION" if sail_mode else "NAVAL_DESCRIPTION"
	_preview_title.text = "SAIL_PREVIEW_TITLE" if sail_mode else "NAVAL_PREVIEW"
	_join_hint.text = "SAIL_BUILD_HINT" if sail_mode else "NAVAL_JOIN_HINT"
	_use.text = "SAIL_BUILD_USE" if sail_mode else "NAVAL_USE"
	_mesh.visible = not sail_mode
	_sail.visible = sail_mode
	_syncing = false
	if sail_mode:
		_refresh_sail()
		_update_camera()
		return
	_blocks = NavalPiece.generate(_kind, _size, _profile)
	var mat := BlockDatabase.get_material_by_id("wood")
	_mesh.mesh = _block_mesh(_blocks, cell)
	_mesh.position = -Vector3(_size) * cell * 0.5
	_summary.text = tr("NAVAL_SUMMARY") % [ItemTrait.number(cell), _blocks.size()]
	var cost := mat.get_cost_for_size(cell) * _blocks.size()
	var have := inventory.get_item_count(mat.item) if inventory else 0
	_cost.text = tr("BUILD_MENU_FREE") if BuildingSystem.free_build else tr("NAVAL_COST") % [cost, have]
	_reason.text = tr("BUILD_MENU_MISSING") % mat.item.get_display_name().to_lower()
	_reason.visible = inventory != null and not BuildingSystem.free_build and have < cost
	_update_camera()


func _refresh_sail() -> void:
	_sail.configure(_sail_design)
	_sail.position = -SailDesign.bounds(_sail_design).get_center()
	_summary.text = tr("SAIL_DESIGN_SUMMARY") % ItemTrait.number(SailDesign.area(_sail_design))
	_show_cost(SailDesign.cost(_sail_design))


func _model_size() -> Vector3:
	return SailDesign.bounds(_sail_design).size if _kind == SAIL_KIND else Vector3(_size) * building_system.cell_size


func _pick() -> void:
	if _kind == SAIL_KIND:
		building_system.pick_sail(_sail_design)
		piece_picked.emit()
		return
	var icon: Texture2D
	if DisplayServer.get_name() != "headless":
		var image := _viewport.get_texture().get_image()
		if image and not image.is_empty():
			icon = ImageTexture.create_from_image(image)
	building_system.pick_naval_piece(_kind, _size, _profile, icon)
	piece_picked.emit()
