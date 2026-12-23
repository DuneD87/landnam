class_name RoadBuildPanel
extends BuildPanel

## Las calzadas del menú de bloques (B → Calzadas): el ancho, lo que es y cómo se hace. «Trazar la
## calzada» cierra el menú y empieza a trazarla punto a punto (RoadPlacer); luego se abre a picazos
## (Road). Gratis: el trabajo es el pico.
signal road_picked(width: float)

var _width := Road.DEFAULT_WIDTH
var _summary: Label


func _init() -> void:
	_controls_width = 560.0


func title() -> String:
	return "ROAD_BUILD_TITLE"


func _build_controls() -> void:
	# Sin vista 3D al lado, la ficha ocupa todo el ancho.
	_inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_label("ROAD_DESCRIPTION", &"StatLabel")
	_controls.add_child(HSeparator.new())
	var row := HBoxContainer.new()
	_controls.add_child(row)
	var field := _add_field(row, "ROAD_WIDTH", func(value: float) -> void:
		_width = value
		_refresh())
	field.min_value = Road.WIDTH_LIMITS.x
	field.max_value = Road.WIDTH_LIMITS.y
	field.step = Road.WIDTH_STEP
	field.suffix = "m"
	field.value = _width
	_summary = _add_label("", &"StatLabel")
	_add_footer("ROAD_BUILD_HINT", "ROAD_BUILD_USE", false)


func _refresh() -> void:
	# Golpes de pico de piedra por cada 10 m en llano (el desbroce): en ladera, más.
	var flat := ceili(Road.PIECE * _width * Road.MIN_WORK / Road.HIT_VOLUME - 0.001) * roundi(10.0 / Road.PIECE)
	_summary.text = tr("ROAD_SUMMARY") % [ItemTrait.number(_width), flat, roundi(Road.MAX_GRADE * 100.0),
		roundi(Road.MAX_LENGTH)]


func _pick() -> void:
	road_picked.emit(_width)
