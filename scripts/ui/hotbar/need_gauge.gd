class_name NeedGauge
extends Control

## Medidor de una necesidad en la consola de la barra rápida (Hotbar): un arco por el canal tallado
## alrededor de un engaste, que arranca del medallón de su icono y se llena desde él en el sentido
## de las agujas del reloj. El medallón late cuando el valor está bajo. La temperatura no se llena:
## un rombo marca dónde está entre el frío (junto al icono) y el calor (la punta), sobre el
## degradado de uno a otro. Dibuja en las coordenadas de la capa: se coloca con place().

enum Mode {FILL, BIPOLAR}

const COLD := Color(0.45, 0.72, 0.98)
const MILD := Color(0.86, 0.82, 0.72)
const HOT := Color(0.95, 0.42, 0.2)
const EMPTY_FILL := 0.002

var mode := Mode.FILL
var color := Color.WHITE
## De 0 a 1, o de -1 a 1 en BIPOLAR.
var value := 1.0
var critical := false

var _centre := Vector2.ZERO
var _radius := 0.0
var _width := 0.0
var _base := 0.0
var _tip := 0.0
var _medallion := Vector2.ZERO
var _medallion_radius := 0.0
var _scale := 1.0
var _time := 0.0
var _drawn_value := 1.0
## Lo que late en crítico, encima y dibujado una sola vez: el aro del medallón y el rojo del arco.
## Cada fotograma solo cambia su opacidad; redibujar el medidor entero costaba 1 ms de CPU.
var _ring := Control.new()
var _alarm := Control.new()


func _init(gauge_mode: Mode, gauge_color: Color) -> void:
	mode = gauge_mode
	color = gauge_color
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for layer: Control in [_alarm, _ring]:
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.visible = false
		add_child(layer)
	_alarm.draw.connect(_draw_alarm)
	_ring.draw.connect(_draw_ring)


## [base_deg] y [tip_deg] son grados desde lo alto del engaste en el sentido de las agujas del
## reloj (como en tools/ui/bake_hotbar_console.py); el medallón, igual, a [medallion_distance].
func place(centre: Vector2, radius: float, width: float, base_deg: float, tip_deg: float,
		medallion_deg: float, medallion_distance: float, medallion_radius: float, ui_scale: float) -> void:
	_centre = centre
	_radius = radius
	_width = width
	_base = deg_to_rad(base_deg - 90.0)
	_tip = deg_to_rad(tip_deg - 90.0)
	_medallion = centre + Vector2.from_angle(deg_to_rad(medallion_deg - 90.0)) * medallion_distance
	_medallion_radius = medallion_radius
	_scale = ui_scale
	queue_redraw()


func set_value(new_value: float, is_critical: bool, delta: float) -> void:
	_time += delta
	value = new_value
	var pulse_changed := is_critical != critical
	critical = is_critical
	if critical:
		var pulse := 0.5 + 0.5 * sin(_time * 6.0)
		_ring.self_modulate.a = 0.35 + 0.5 * pulse
		_alarm.self_modulate.a = 0.5 * pulse
	# Las necesidades decaen muy despacio. Acumula hasta una décima de píxel
	# desde el último dibujo, salvo al vaciarse, llenarse o cambiar de aviso.
	if not pulse_changed:
		if value == _drawn_value:
			return
		var travel := absf((value - _drawn_value) * (_tip - _base)) * _radius
		if mode == Mode.BIPOLAR:
			travel *= 0.5
		elif (value <= EMPTY_FILL) != (_drawn_value <= EMPTY_FILL):
			queue_redraw()
			return
		if travel < 0.1 and absf(value) < 1.0:
			return
	queue_redraw()


func _draw() -> void:
	if _radius <= 0.0:
		return
	_drawn_value = value
	if mode == Mode.FILL:
		_draw_fill(self, color)
	else:
		_draw_bipolar()
	_ring.visible = critical
	_alarm.visible = critical and mode == Mode.FILL
	_ring.queue_redraw()
	_alarm.queue_redraw()


func _draw_ring() -> void:
	_ring.draw_arc(_medallion, _medallion_radius + 2.5 * _scale, 0.0, TAU, 48,
		GameTheme.BLOOD.lightened(0.2), 2.0 * _scale, true)


func _draw_alarm() -> void:
	_draw_fill(_alarm, GameTheme.BLOOD.lightened(0.15))


func _angle_at(t: float) -> float:
	return lerpf(_base, _tip, t)


func _draw_fill(canvas: Control, tint: Color) -> void:
	var t := clampf(value, 0.0, 1.0)
	if t <= EMPTY_FILL:
		return
	var points := maxi(4, int(48 * t))
	canvas.draw_arc(_centre, _radius, _base, _angle_at(t), points, tint.darkened(0.25), _width, true)
	# Brillo por el lado de fuera, como el del líquido de las orbes.
	canvas.draw_arc(_centre, _radius + _width * 0.22, _base, _angle_at(t), points, Color(tint.lightened(0.25), 0.8),
		_width * 0.32, true)


func _draw_bipolar() -> void:
	var segments := 24
	for i in segments:
		var a := float(i) / segments
		var b := float(i + 1) / segments
		draw_arc(_centre, _radius, _angle_at(a), _angle_at(b), 3, Color(_temperature_color(a), 0.32), _width, true)
	# Del medio al valor, vivo.
	var t := clampf(value * 0.5 + 0.5, 0.0, 1.0)
	var lo := minf(t, 0.5)
	var hi := maxf(t, 0.5)
	var steps := maxi(1, int((hi - lo) * segments))
	for i in steps:
		var a := lerpf(lo, hi, float(i) / steps)
		var b := lerpf(lo, hi, float(i + 1) / steps)
		draw_arc(_centre, _radius, _angle_at(a), _angle_at(b), 3, _temperature_color((a + b) * 0.5), _width * 0.7, true)
	var at := _centre + Vector2.from_angle(_angle_at(t)) * _radius
	draw_colored_polygon(SagaFrame.diamond(at, 6.5 * _scale), GameTheme.INK)
	draw_colored_polygon(SagaFrame.diamond(at, 5.0 * _scale), GameTheme.BONE if not critical else _temperature_color(t))
	draw_colored_polygon(SagaFrame.diamond(at, 2.0 * _scale), GameTheme.INK)


## Del frío (0) al calor (1), pasando por templado en el medio.
static func _temperature_color(t: float) -> Color:
	return COLD.lerp(MILD, t * 2.0) if t < 0.5 else MILD.lerp(HOT, t * 2.0 - 1.0)
