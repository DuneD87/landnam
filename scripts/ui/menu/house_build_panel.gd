class_name HouseBuildPanel
extends BuildPreviewPanel

## La casa del menú de bloques (B → Casas), a medida como el pozo: la forma (casa larga, en L, redonda,
## torre cuadrada o campanario) y sus medidas (HouseDesign.fields: largo, ancho o lado, ala, diámetro,
## pisos, chimeneas y, en las torres, si acaban en paja o en almenas), con su vista (que se gira
## arrastrando), lo que mide y lo que cuesta. «Colocar la casa» cierra el menú y la pone a colocar como un
## blueprint (BlueprintPlacer, con la obra y la House).
signal house_picked(design: Dictionary)

## Las medidas numéricas, cada una con su fila (se ven las de la forma elegida).
const AXES := ["length", "width", "wing", "diameter", "floors", "chimneys"]
const AXIS_LABELS := ["HOUSE_LENGTH", "HOUSE_WIDTH", "HOUSE_WING", "HOUSE_DIAMETER", "HOUSE_FLOORS", "HOUSE_CHIMNEYS"]
## El texto de cada forma: nombre, descripción y consejo.
const SHAPE_TEXT := {
	"long": ["HOUSE_SHAPE_LONG", "HOUSE_DESCRIPTION", "HOUSE_BUILD_HINT"],
	"ell": ["HOUSE_SHAPE_ELL", "HOUSE_DESC_ELL", "HOUSE_HINT_ELL"],
	"round": ["HOUSE_SHAPE_ROUND", "HOUSE_DESC_ROUND", "HOUSE_HINT_ROUND"],
	"tower": ["HOUSE_SHAPE_TOWER", "HOUSE_DESC_TOWER", "HOUSE_HINT_TOWER"],
	"bell": ["HOUSE_SHAPE_BELL", "HOUSE_DESC_BELL", "HOUSE_HINT_BELL"],
}

var _design := {}
var _shape: OptionButton
var _top: OptionButton
var _top_label: Label
var _description: Label
var _hint: Label
var _summary: Label


func _init() -> void:
	_zoom_min = 0.4
	_margin = 1.15


func title() -> String:
	return "HOUSE_BUILD_TITLE"


func _build_controls() -> void:
	var shapes := HouseDesign.SHAPES.map(func(shape: String) -> String: return SHAPE_TEXT[shape][0])
	_shape = _add_option(_controls, shapes, _pick_shape)
	_description = _add_label("HOUSE_DESCRIPTION", &"StatLabel")
	_controls.add_child(HSeparator.new())
	var grid := _add_fields_grid()
	for axis in AXES.size():
		var key: String = AXES[axis]
		var field := _add_field(grid, AXIS_LABELS[axis], func(value: float) -> void:
			_design[key] = roundi(value)
			_refresh())
		# El ancho y el diámetro van de dos en dos: impares, para que la cumbrera y la puerta caigan en
		# una fila.
		field.step = 2.0 if key in ["width", "diameter"] else 1.0
		field.rounded = true
		# Los pisos no tienen tope: las flechas llegan a FLOORS.y y se puede escribir más.
		field.allow_greater = key == "floors"
		if key in ["length", "width", "wing", "diameter"]:
			field.suffix = "m"
	_top_label = _add_row_label(grid, "HOUSE_TOP")
	var tops := HouseDesign.TOPS.map(func(top: String) -> String: return "HOUSE_TOP_" + top.to_upper())
	_top = _add_option(grid, tops, func(index: int) -> void:
		_design.top = HouseDesign.TOPS[index]
		_refresh())
	_summary = _add_label("", &"StatLabel")
	_cost = _add_label("", &"ValueLabel")
	_hint = _add_footer("HOUSE_BUILD_HINT", "HOUSE_BUILD_USE")


func _pick_shape(index: int) -> void:
	var shape: String = HouseDesign.SHAPES[index]
	_design.shape = shape
	_design.floors = HouseDesign.SHAPE_FLOORS[shape]
	# Las torres dejan las chimeneas a 0: la casa vuelve con una.
	if HouseDesign.has_stacks(_design):
		_design.chimneys = maxi(int(_design.get("chimneys", 0)), 1)
	_refresh()


func _refresh() -> void:
	_design = HouseDesign.normalize(_design)
	var shape: String = _design.shape
	var shown := HouseDesign.fields(shape)
	_syncing = true
	_shape.selected = HouseDesign.SHAPES.find(shape)
	_top.selected = HouseDesign.TOPS.find(str(_design.top))
	_top_label.visible = "top" in shown
	_top.visible = "top" in shown
	for axis in AXES.size():
		var key: String = AXES[axis]
		var range_limits := HouseDesign.limit(_design, key)
		_fields[axis].min_value = range_limits.x
		_fields[axis].max_value = maxi(range_limits.x, range_limits.y)
		_fields[axis].value = int(_design[key])
		_fields[axis].visible = key in shown
		_field_labels[axis].visible = key in shown
		# En las torres, el ancho es el lado; en la iglesia, lo que se elige es su torre.
		if key == "width":
			_field_labels[axis].text = "HOUSE_TOWER_SIDE" if shape == "bell" \
				else "HOUSE_SIDE" if shape == "tower" else "HOUSE_WIDTH"
		elif key == "floors":
			_field_labels[axis].text = "HOUSE_TOWER_FLOORS" if shape == "bell" else "HOUSE_FLOORS"
	_description.text = SHAPE_TEXT[shape][1]
	_hint.text = SHAPE_TEXT[shape][2]
	_syncing = false

	var data := HouseDesign.blueprint(_design)
	_mesh.mesh = _block_mesh(GridBlueprint.blocks_dict(data.grids[0]), HouseDesign.CELL)
	_mesh.position = -HouseDesign.outer_size(_design) * 0.5
	var size := HouseDesign.span(_design)
	var parts: Array[String] = [tr("HOUSE_SUMMARY_SIZE") % [size.x, size.y, int(_design.floors),
		ItemTrait.number(HouseDesign.outer_size(_design).y)]]
	if HouseDesign.has_stacks(_design):
		parts.append(tr("HOUSE_SUMMARY_CHIMNEYS") % int(_design.chimneys))
	elif HouseDesign.hearth_count(_design) > 0:
		parts.append(tr("HOUSE_SUMMARY_HEARTH"))
	if shape == "bell":
		parts.append(tr("HOUSE_SUMMARY_BELL"))
	if HouseDesign.battlements(_design):
		parts.append(tr("HOUSE_SUMMARY_BATTLEMENTS"))
	parts.append(tr("HOUSE_SUMMARY_BLOCKS"))
	_summary.text = " · ".join(parts)
	_show_cost(HouseDesign.cost(_design), "", "SITE_PLACE_MISSING")
	_update_camera()


func _model_size() -> Vector3:
	return HouseDesign.outer_size(_design)


func _pick() -> void:
	house_picked.emit(_design.duplicate())
