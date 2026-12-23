class_name WallBuildPanel
extends BuildPreviewPanel

## Las murallas del menú de bloques (B → Murallas): el alto y el grueso del muro, las torres (redondas o
## cuadradas, su medida, los pisos que suben sobre el adarve y si acaban en almenas o en paja) y el
## portón (ancho y alto del paso), con la vista de una muestra (una torre, un lienzo, el portón y otro
## lienzo; se gira arrastrando) y lo que cuesta. «Trazar la muralla» cierra el menú y empieza a trazarla
## punto a punto (WallPlacer); luego se abre su terreno a pico y se levantan sus obras con el martillo.
signal wall_picked(design: Dictionary)

const AXES := ["floors", "thickness", "tower_size", "tower_above", "gate_width", "gate_height"]
const AXIS_LABELS := ["WALL_HEIGHT", "WALL_THICKNESS", "WALL_TOWER_SIZE", "WALL_TOWER_ABOVE", "WALL_GATE_WIDTH",
	"WALL_GATE_HEIGHT"]

var _design := WallDesign.normalize({})
var _shape: OptionButton
var _top: OptionButton
var _summary: Label
## Las obras de la muestra y lo que ocupan juntas.
var _meshes: Array[MeshInstance3D] = []
var _bounds := AABB()


func _init() -> void:
	_controls_width = 460.0
	_field_width = 170.0
	_yaw = 0.7
	_pitch = 0.4
	_zoom_min = 0.3
	_margin = 1.1


func title() -> String:
	return "WALL_BUILD_TITLE"


func _build_controls() -> void:
	_add_label("WALL_DESCRIPTION", &"StatLabel")
	_controls.add_child(HSeparator.new())
	var grid := _add_fields_grid()
	for axis in AXES.size():
		var key: String = AXES[axis]
		if key == "tower_size":
			_add_row_label(grid, "WALL_TOWER_SHAPE")
			_shape = _add_option(grid, ["WALL_TOWER_ROUND", "WALL_TOWER_SQUARE"], func(index: int) -> void:
				_design.tower_shape = WallDesign.TOWER_SHAPES[index]
				_design.tower_size = (WallDesign.TOWER_SIZE[_design.tower_shape] as Vector2i).x
				_refresh())
		var field := _add_field(grid, AXIS_LABELS[axis], func(value: float) -> void:
			_design[key] = roundi(value)
			_refresh())
		field.step = 2.0 if key in ["tower_size", "gate_width"] else 1.0
		field.rounded = true
		if key in ["thickness", "tower_size", "gate_width", "gate_height"]:
			field.suffix = "m"
		if key == "tower_above":
			_add_row_label(grid, "HOUSE_TOP")
			var tops := HouseDesign.TOPS.map(func(top: String) -> String: return "HOUSE_TOP_" + top.to_upper())
			_top = _add_option(grid, tops, func(index: int) -> void:
				_design.tower_top = HouseDesign.TOPS[index]
				_refresh())
	_summary = _add_label("", &"StatLabel")
	_add_footer("WALL_BUILD_HINT", "WALL_BUILD_USE", false)


## Las obras de la muestra se rehacen en cada _refresh.
func _build_model() -> void:
	pass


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
		var instance := MeshInstance3D.new()
		instance.mesh = _block_mesh(GridBlueprint.blocks_dict(data.grids[0]), WallDesign.CELL)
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


func _model_size() -> Vector3:
	return _bounds.size


func _pick() -> void:
	wall_picked.emit(_design.duplicate())
