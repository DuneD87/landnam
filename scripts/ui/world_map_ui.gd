class_name WorldMapUI extends CanvasLayer

signal closed()

## Mapa mundial que se abre con M. Dibuja el equirect precomputado del planeta más cercano al
## jugador (ver PlanetWorldMap) con world_map.gdshader, más la posición y el rumbo del jugador.
##
## La UI no calcula nada del mundo: solo consulta el WorldMapData ya horneado, así lo que se ve
## aquí y lo que responden las consultas de gameplay es literalmente el mismo dato.

const SHADER_PATH := "res://shaders/ui/world_map.gdshader"

const MIN_ZOOM := 1.0
const MAX_ZOOM := 64.0
const ZOOM_STEP := 1.25
const MARKER_RADIUS := 26.0
const PAN_THRESHOLD := 5.0

## Anchura de terreno (en metros) que se ve al abrir el mapa. A zoom 1 cabe el planeta entero, y en
## un planeta de radio 30000 eso son ~157 m por píxel: el marcador del jugador no se movería de
## forma perceptible andando. Se abre encuadrado a escala de andar y ya se aleja quien quiera.
const DEFAULT_VIEW_SPAN := 20000.0

## Área mínima (fracción de la superficie del planeta) para rotular un cuerpo de agua. Baja con el
## zoom: de lejos solo se nombran océanos y mares, de cerca también los lagos.
const LABEL_AREA_AT_MIN_ZOOM := 0.004
const LABEL_AREA_AT_MAX_ZOOM := 0.000004

var player: Node3D
var markers := MapMarkers.new()

var _panel: PanelContainer
var _title: Label
var _frame: Control
var _map_rect: ColorRect
var _overlay: _Overlay
var _status: Label
var _info_left: Label
var _info_right: Label
var _mark_here_button: Button
var _hint: Label
var _marker_editor: MapMarkerEditor
var _planet_id := ""
var _editing_marker := 0
var _pending_marker_uv := Vector2(-1.0, -1.0)
var _press_position := Vector2.ZERO
var _panning := false
## Tras devolver el cursor al centro (_trackpad_pan): el salto que eso genera no se cuenta.
var _recentered := false

var _material: ShaderMaterial
var _world_map: PlanetWorldMap
var _connected_map: PlanetWorldMap
var _zoom: float = 1.0
var _offset: Vector2 = Vector2.ZERO
var _dragging: bool = false
var _hover_uv: Vector2 = Vector2(-1.0, -1.0)
## El centrado se aplaza a _process: al abrir por primera vez el marco aún no tiene tamaño.
var _needs_center: bool = false
## Mientras esté activo la vista sigue al jugador. Se suelta al arrastrar y se recupera con el botón.
var _follow: bool = true
## Superpone las flechas de dirección del oleaje (ver el botón "Olas" y wave_arrow en el shader).
var _show_wave_arrows: bool = false
## Contrasta el mapa con el terreno real bajo el jugador (ver _diagnose).
var _debug_check: bool = false


## Control con el _draw delegado, para poder pintar los marcadores encima del mapa sin que les
## afecte el ShaderMaterial del TextureRect (el material tiñe todo el CanvasItem, marcas incluidas).
class _Overlay extends Control:
	var painter: Callable

	func _draw() -> void:
		if painter.is_valid():
			painter.call(self)


func _ready() -> void:
	layer = 12
	_build_ui()
	visible = false


func setup(player_node: Node3D) -> void:
	player = player_node


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func open() -> void:
	if player == null:
		return
	_resolve_world_map()
	visible = true
	_refresh_map_source()
	_hint.text = tr("MAP_HINT") + ("  ·  " + tr("MAP_HINT_TRAVEL") if FastTravel.is_enabled() else "")


func close() -> void:
	cancel_marker_edit()
	visible = false
	_dragging = false
	closed.emit()


func _process(_delta: float) -> void:
	if not visible:
		return
	if _needs_center and _frame.size.x > 0.0:
		_center_on_player()
		_needs_center = false
	elif _follow:
		_center_on_player()
	_layout_map()
	_update_info()
	_overlay.queue_redraw()


# --------------------------------------------------------------------------------------------
#  Construcción de la UI
# --------------------------------------------------------------------------------------------

func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.03, 0.05, 0.82)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 48)
	add_child(margin)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _panel_style())
	margin.add_child(_panel)

	var inner := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		inner.add_theme_constant_override("margin_" + side, 14)
	_panel.add_child(inner)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	inner.add_child(column)

	column.add_child(_build_header())

	_frame = Control.new()
	_frame.clip_contents = true
	_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	_frame.gui_input.connect(_on_frame_input)
	_frame.mouse_exited.connect(func() -> void: _hover_uv = Vector2(-1.0, -1.0))
	column.add_child(_frame)

	# Un ColorRect basta: el mapa de alturas entra por uniform, no como textura del nodo (ver la
	# cabecera del shader). Solo aporta el rectángulo y sus UV de 0 a 1.
	_map_rect = ColorRect.new()
	_map_rect.color = Color(0.08, 0.10, 0.13)
	_map_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_map_rect)

	_overlay = _Overlay.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.painter = _paint_overlay
	_frame.add_child(_overlay)

	_status = Label.new()
	_status.set_anchors_preset(Control.PRESET_CENTER)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	_frame.add_child(_status)

	_marker_editor = MapMarkerEditor.new()
	_frame.add_child(_marker_editor)
	_marker_editor.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_marker_editor.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_marker_editor.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_marker_editor.position = -_marker_editor.size - Vector2(16.0, 16.0)
	_marker_editor.submitted.connect(_save_marker)
	_marker_editor.deleted.connect(_delete_marker)
	_marker_editor.cancelled.connect(cancel_marker_edit)

	column.add_child(_build_footer())


func _build_header() -> Control:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)

	_title = Label.new()
	_title.text = "MAP_TITLE"
	_title.add_theme_font_size_override("font_size", 20)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)

	var center_button := Button.new()
	center_button.text = "MAP_CENTER"
	center_button.pressed.connect(func() -> void: _follow = true)
	header.add_child(center_button)

	_mark_here_button = Button.new()
	_mark_here_button.text = "MAP_MARKER_HERE"
	_mark_here_button.pressed.connect(func() -> void: _edit_marker_at(_player_uv()))
	header.add_child(_mark_here_button)

	# Contraste con el terreno real: sirve para separar "el mapa está mal orientado" de "el mapa
	# es correcto pero a 92 m por téxel no representa lo que tienes delante".
	var debug_button := CheckBox.new()
	debug_button.text = "MAP_CONTRAST"
	debug_button.toggled.connect(func(on: bool) -> void: _debug_check = on)
	header.add_child(debug_button)

	# Dibuja sobre el mapa hacia dónde viaja el oleaje. Separa "el campo de orilla está mal horneado"
	# de "el campo está bien y quien lo consume mal es el agua", que a ojo no se distingue.
	var waves_button := CheckBox.new()
	waves_button.text = "MAP_WAVES"
	waves_button.toggled.connect(func(on: bool) -> void:
		_show_wave_arrows = on
		if _material != null:
			_material.set_shader_parameter("show_wave_arrows", on))
	header.add_child(waves_button)

	var close_button := Button.new()
	close_button.text = "X"
	close_button.pressed.connect(close)
	header.add_child(close_button)
	return header


func _build_footer() -> Control:
	var column := VBoxContainer.new()
	_hint = Label.new()
	_hint.text = "MAP_HINT"
	_hint.add_theme_color_override("font_color", Color(0.65, 0.7, 0.78))
	column.add_child(_hint)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 24)
	column.add_child(footer)

	_info_left = Label.new()
	_info_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(_info_left)

	_info_right = Label.new()
	_info_right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_info_right.add_theme_color_override("font_color", Color(0.72, 0.82, 0.92))
	footer.add_child(_info_right)
	return column


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.08, 0.10, 0.96)
	style.border_color = Color(0.30, 0.34, 0.40)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	return style


# --------------------------------------------------------------------------------------------
#  Fuente de datos
# --------------------------------------------------------------------------------------------

## Busca el PlanetWorldMap del planeta más cercano al jugador y se suscribe a su horneado.
func _resolve_world_map() -> void:
	if player.has_method("update_nearest_planet"):
		player.update_nearest_planet()
	var loader = player.get("planet")
	var found: PlanetWorldMap = loader.get("world_map") if loader != null else null
	var planet_id: String = loader.entity_id if loader != null else ""
	if planet_id != _planet_id:
		cancel_marker_edit()
	_planet_id = planet_id
	if found == _world_map:
		return

	_world_map = found
	_material = null
	_map_rect.material = null
	if _connected_map != null and is_instance_valid(_connected_map):
		_connected_map.map_ready.disconnect(_on_map_ready)
		_connected_map = null
	if _world_map != null:
		_world_map.map_ready.connect(_on_map_ready)
		_connected_map = _world_map
	_title.text = tr("MAP_TITLE_PLANET") % (loader.name if loader != null else "?")


func _on_map_ready(_map: WorldMapData) -> void:
	if visible:
		_refresh_map_source()


## Deja el TextureRect y el material apuntando al mapa actual, o el mensaje de espera si aún no está.
func _refresh_map_source() -> void:
	_mark_here_button.disabled = not _can_mark()
	if _world_map == null:
		_status.text = "MAP_NO_MAP"
		_status.visible = true
		return
	if not _world_map.is_ready():
		_status.text = "MAP_GENERATING"
		_status.visible = true
		return
	_status.visible = false
	if _material != null:
		return

	var map := _world_map.map
	_material = make_material(map, player.get("planet"))
	if _material == null:
		_status.text = "MAP_NO_SHADER"
		_status.visible = true
		return
	_map_rect.material = _material
	_material.set_shader_parameter("show_wave_arrows", _show_wave_arrows)
	# Encuadre inicial a escala humana, no el planeta entero: ver DEFAULT_VIEW_SPAN.
	_zoom = clampf(TAU * map.radius / DEFAULT_VIEW_SPAN, MIN_ZOOM, MAX_ZOOM)
	_follow = true
	_needs_center = true


## Material del mapa de `map`, el planeta de `loader`. El minimapa usa el mismo: los dos pintan el
## mismo dato con el mismo shader. Null si el shader no carga.
static func make_material(map: WorldMapData, loader: Node) -> ShaderMaterial:
	var shader := load(SHADER_PATH) as Shader
	if shader == null:
		push_error("[world-map] no se pudo cargar %s" % SHADER_PATH)
		return null
	var material := ShaderMaterial.new()
	material.shader = shader
	_apply_map_params(material, map)
	_apply_planet_params(material, map, loader)
	return material


static func _apply_map_params(material: ShaderMaterial, map: WorldMapData) -> void:
	material.set_shader_parameter("height_map", map.height_texture())
	material.set_shader_parameter("height_texel", Vector2(1.0 / map.size.x, 1.0 / map.size.y))
	material.set_shader_parameter("body_radius", map.radius)
	material.set_shader_parameter("height_min", map.height_min)
	material.set_shader_parameter("height_range", map.height_span)
	material.set_shader_parameter("sea_height", map.sea_level_radius - map.radius)
	material.set_shader_parameter("has_water", map.has_water)

	if map.has_water and not map.body_ids.is_empty():
		# El int32 de cada téxel se reinterpreta como RGBA8 sin recorrer el array; el shader lo
		# vuelve a montar byte a byte (por eso se muestrea con filter_nearest).
		material.set_shader_parameter("body_map", map.body_texture())
		material.set_shader_parameter("has_body_map", true)

	if map.has_shore_field():
		material.set_shader_parameter("shore_map", map.shore_texture())
		material.set_shader_parameter("has_shore_map", true)


## Escala la rampa hipsométrica al relieve real de este planeta y hereda del bioma polar la latitud
## a la que empieza el casquete de hielo y las regiones de jungla y basalto. La paleta es
## cartográfica a propósito, no la del terreno (ver la cabecera del shader).
static func _apply_planet_params(material: ShaderMaterial, map: WorldMapData, loader: Node) -> void:
	# Escalas sacadas del relieve REAL, no del rango del horneado: si no, toda la tierra cae en el
	# mismo tramo de la rampa y el mapa sale de un solo color.
	material.set_shader_parameter("land_stops", map.land_height_stops())
	material.set_shader_parameter("deep_depth", map.water_depth_percentile())

	# Marco del oleaje y umbral de profundidad copiados del material del agua: si el mapa los
	# supusiera por su cuenta, las flechas apuntarían a un sitio y el agua se movería hacia otro.
	var ocean = loader.get("water_sphere") if loader != null else null
	var water_mat := (ocean.quadtree_material as ShaderMaterial) if ocean != null else null
	if water_mat != null:
		for pair in [["wave_pole", "swell_pole"], ["wave_direction", "swell_direction"],
				["shore_reach", "shore_reach"], ["shore_range", "shore_range"],
				["shore_fade", "shore_fade"]]:
			# get_shader_parameter devuelve null para todo lo que el .tres no sobrescriba, que es
			# justo el caso de los que viven en el default del shader. Sin este relevo el mapa se
			# quedaría con su propia copia del valor y los dos se separarían en silencio.
			var value: Variant = water_mat.get_shader_parameter(pair[0])
			if value == null and water_mat.shader != null:
				value = RenderingServer.shader_get_parameter_default(
					water_mat.shader.get_rid(), pair[0])
			if value != null:
				material.set_shader_parameter(pair[1], value)

	var planet: Planet = loader.get("planet") if loader != null else null
	if planet == null:
		return
	# biome_latitude_ranges va de -90 a 90, un corte por frontera de bioma. El primero es el borde
	# del casquete polar; el del bioma central marca hasta dónde llega la banda árida.
	planet.climate.apply_regions(material)
	var ranges := planet.definition.biome_latitude_ranges
	if ranges.size() < 2:
		return
	material.set_shader_parameter("snow_latitude", absf(float(ranges[1])))
	var middle := ranges.size() / 2 - 1
	if middle >= 1:
		material.set_shader_parameter("arid_latitude", absf(float(ranges[middle])))


# --------------------------------------------------------------------------------------------
#  Vista: zoom, desplazamiento y colocación
# --------------------------------------------------------------------------------------------

## Tamaño del mapa dibujado. La base es el mayor rectángulo 2:1 que cabe en el marco.
func _map_size() -> Vector2:
	var frame := _frame.size
	var base := Vector2(minf(frame.x, frame.y * 2.0), minf(frame.x * 0.5, frame.y))
	return base * _zoom


func _layout_map() -> void:
	_clamp_offset()
	_map_rect.position = _offset
	_map_rect.size = _map_size()
	_marker_editor.position = _frame.size - _marker_editor.size \
		- Vector2.ONE * 16.0 * MapMarkerEditor.ui_scale_for(get_viewport())
	# El paso de las flechas se mide en píxeles de pantalla: sin esto crecerían con el zoom en vez
	# de aparecer más.
	if _material != null:
		_material.set_shader_parameter("map_size_px", _map_rect.size)


## Mantiene el mapa cubriendo el marco (o centrado si el zoom aún no lo llena).
func _clamp_offset() -> void:
	var frame := _frame.size
	var ms := _map_size()
	_offset.x = (frame.x - ms.x) * 0.5 if ms.x <= frame.x else clampf(_offset.x, frame.x - ms.x, 0.0)
	_offset.y = (frame.y - ms.y) * 0.5 if ms.y <= frame.y else clampf(_offset.y, frame.y - ms.y, 0.0)


## Coloca la vista con el jugador en el centro del marco.
func _center_on_player() -> void:
	var uv := _player_uv()
	if uv.x < 0.0:
		return
	var ms := _map_size()
	_offset = _frame.size * 0.5 - uv * ms
	_clamp_offset()


func _on_frame_input(event: InputEvent) -> void:
	# Los eventos de los controles de la ficha pueden propagarse al marco; solo el mapa
	# responde a los clics, arrastres y rueda que comienzan fuera de ella.
	if event is InputEventMouse and not _dragging and _marker_editor.visible \
			and _marker_editor.get_rect().has_point(event.position):
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					_apply_zoom(ZOOM_STEP, event.position)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_apply_zoom(1.0 / ZOOM_STEP, event.position)
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_dragging = true
					_panning = false
					_press_position = event.position
				else:
					if _dragging and not _panning:
						var id := _marker_at(event.position)
						if event.ctrl_pressed and FastTravel.is_enabled():
							_dragging = false
							_travel_to(_uv_at(event.position))
							return
						if id != 0:
							_edit_marker_at(markers.get_marker(id).uv, id)
						else:
							cancel_marker_edit()
					_dragging = false
			MOUSE_BUTTON_RIGHT:
				if event.pressed:
					var id := _marker_at(event.position)
					var uv: Vector2 = markers.get_marker(id).uv if id != 0 else _uv_at(event.position)
					_edit_marker_at(uv, id)
	elif event is InputEventMouseMotion:
		_hover_uv = _uv_at(event.position)
		if not _dragging and _trackpad_pan(event):
			return
		if _dragging:
			if not _panning and event.position.distance_to(_press_position) < PAN_THRESHOLD:
				return
			_panning = true
			# Arrastrar es tomar el control de la vista: deja de seguir al jugador hasta que se
			# pulse "Centrar en mí", o el desplazamiento se desharía al frame siguiente.
			_follow = false
			_offset += event.relative
			_clamp_offset()


## Con el mando en uso (Gamepad.pad_in_use), el ratón que se mueve sin botones es el trackpad: arrastra el
## mapa como si se pulsara. El cursor del stick izquierdo (Gamepad.VIRTUAL_DEVICE) no. Cerca del borde de la
## pantalla el cursor vuelve al centro del mapa, para seguir arrastrando hacia ese lado. Si arrastra.
func _trackpad_pan(event: InputEventMouseMotion) -> bool:
	if not Gamepad.pad_in_use or event.device == Gamepad.VIRTUAL_DEVICE or event.button_mask != 0:
		return false
	if _recentered:
		_recentered = false
		# El salto de warp_mouse, no el dedo.
		if event.relative.length() > _frame.size.length() * 0.1:
			return true
	_follow = false
	_offset += event.relative
	_clamp_offset()
	var margin := _frame.size * 0.15
	var inner := Rect2(margin, _frame.size - margin * 2.0)
	if not inner.has_point(event.position):
		_recentered = true
		_frame.warp_mouse(_frame.size * 0.5)
	return true


## Zoom anclado al cursor: el punto del mapa bajo el ratón no se mueve.
func _apply_zoom(factor: float, pivot: Vector2) -> void:
	var previous := _zoom
	_zoom = clampf(_zoom * factor, MIN_ZOOM, MAX_ZOOM)
	if is_equal_approx(previous, _zoom):
		return
	var ratio := _zoom / previous
	_offset = pivot - (pivot - _offset) * ratio
	_clamp_offset()


## Coordenada equirect bajo un punto del marco, o (-1,-1) si cae fuera del mapa.
func _uv_at(point: Vector2) -> Vector2:
	var ms := _map_size()
	if ms.x <= 0.0 or ms.y <= 0.0:
		return Vector2(-1.0, -1.0)
	var uv := (point - _offset) / ms
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return Vector2(-1.0, -1.0)
	return uv


## Viaje rápido de depuración (FastTravel): cierra el mapa y deja al jugador en ese punto.
func _travel_to(uv: Vector2) -> void:
	if uv.x < 0.0 or player == null or not ("fast_travel" in player) or player.fast_travel == null:
		return
	if player.fast_travel.travel(WorldMapData.uv_to_dir(uv)):
		close()


func _point_of_uv(uv: Vector2) -> Vector2:
	return _offset + uv * _map_size()


func _player_uv() -> Vector2:
	if _world_map == null or player == null:
		return Vector2(-1.0, -1.0)
	return _world_map.get_uv(player.global_position)


# --------------------------------------------------------------------------------------------
#  Marcadores e información
# --------------------------------------------------------------------------------------------

func _paint_overlay(canvas: Control) -> void:
	if _world_map == null or not _world_map.is_ready():
		return
	_draw_rivers(canvas)
	_draw_trails(canvas)
	_draw_settlements(canvas)
	_draw_body_labels(canvas)
	_draw_saved_markers(canvas)
	_draw_player_marker(canvas)


func _can_mark() -> bool:
	return _world_map != null and _world_map.is_ready() and not _planet_id.is_empty()


## El radio de selección se mide en pantalla, igual que los iconos: el zoom solo cambia su sitio.
func _marker_at(point: Vector2) -> int:
	if not _can_mark() or not Rect2(Vector2.ZERO, _frame.size).has_point(point):
		return 0
	var nearest := 0
	var distance := (MARKER_RADIUS + 4.0) * MapMarkerEditor.ui_scale_for(get_viewport())
	for marker in markers.for_planet(_planet_id):
		# Las de los encargos (id negativo) no se editan.
		if int(marker.id) < 0:
			continue
		var separation := point.distance_to(_point_of_uv(marker.uv))
		if separation <= distance:
			distance = separation
			nearest = marker.id
	return nearest


func _edit_marker_at(uv: Vector2, id: int = 0) -> void:
	if not _can_mark() or not MapMarkers.is_valid_uv(uv):
		return
	_dragging = false
	_editing_marker = id
	_pending_marker_uv = uv
	_marker_editor.edit(markers.get_marker(id), uv)
	_overlay.queue_redraw()


func cancel_marker_edit() -> bool:
	if _marker_editor == null or not _marker_editor.visible:
		return false
	_marker_editor.close()
	_editing_marker = 0
	_pending_marker_uv = Vector2(-1.0, -1.0)
	return true


func _save_marker(icon: String, marker_name: String) -> void:
	if not _can_mark() or not _marker_editor.visible:
		return
	if _editing_marker == 0:
		markers.add(_planet_id, _pending_marker_uv, icon, marker_name)
	else:
		markers.update(_editing_marker, icon, marker_name)
	cancel_marker_edit()


func _delete_marker() -> void:
	if _marker_editor.visible and _editing_marker != 0:
		markers.remove(_editing_marker)
	cancel_marker_edit()


func restore_markers(data: Variant) -> void:
	cancel_marker_edit()
	markers.load_data(data)


## La muerte usa el planeta vivo, sin depender del mapa abierto ni del horneado del terreno.
func mark_last_death() -> void:
	if not is_instance_valid(player):
		return
	var loader = player.get("planet")
	var map_source: PlanetWorldMap = loader.get("world_map") if loader != null else null
	if map_source == null:
		return
	var id := markers.record_death(str(loader.entity_id), map_source.get_uv(player.global_position))
	if id != 0:
		if _editing_marker == id:
			cancel_marker_edit()
		_overlay.queue_redraw()


func _draw_saved_markers(canvas: Control) -> void:
	var font := canvas.get_theme_default_font()
	var hovered := _marker_at(_frame.get_local_mouse_position())
	var ui_scale := MapMarkerEditor.ui_scale_for(get_viewport())
	var radius := MARKER_RADIUS * ui_scale
	var icon_size := Vector2.ONE * 42.0 * ui_scale
	var font_size := roundi(18.0 * ui_scale)
	for marker in markers.for_planet(_planet_id):
		var point := _point_of_uv(marker.uv)
		if not Rect2(Vector2.ZERO, canvas.size).grow(radius).has_point(point):
			continue
		var selected: bool = marker.id == _editing_marker or marker.id == hovered
		canvas.draw_circle(point, radius, Color(0.025, 0.035, 0.045, 0.92))
		var ring := Color(0.65, 0.7, 0.75, 0.6)
		if selected:
			ring = Color(1.0, 0.85, 0.45)
		elif marker.get("kind", "") == "quest":
			# Los encargos, en ámbar.
			ring = Color(1.0, 0.68, 0.25, 0.95)
		canvas.draw_arc(point, radius, 0.0, TAU, 48, ring, 2.0 * ui_scale, true)
		canvas.draw_texture_rect(MapMarkerEditor.ICON_TEXTURES[marker.icon],
			Rect2(point - icon_size * 0.5, icon_size), false)
		if font != null and (selected or not marker.name.is_empty() \
				or marker.get("kind", "") == MapMarkers.LAST_DEATH):
			var text := MapMarkers.display_name(marker)
			var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			var label_pos := point + Vector2(-width * 0.5, radius + 24.0 * ui_scale)
			canvas.draw_string_outline(font, label_pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1,
				font_size, roundi(5.0 * ui_scale), Color(0.02, 0.03, 0.04, 0.95))
			canvas.draw_string(font, label_pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1,
				font_size, Color(0.95, 0.97, 1.0))
	# El alta aún no aceptada se señala sin insertarla en los datos de la partida.
	if _marker_editor.visible and _editing_marker == 0:
		var point := _point_of_uv(_pending_marker_uv)
		canvas.draw_arc(point, radius + 5.0 * ui_scale, 0.0, TAU, 48,
			Color(1.0, 0.85, 0.45), 2.0 * ui_scale, true)


## Los ríos (RiverMap), debajo de las sendas: de lejos con los trazos simplificados, cada trozo con
## su anchura, y solo los que caen en el marco.
func _draw_rivers(canvas: Control) -> void:
	var loader = player.get("planet")
	var core: Planet = loader.get("planet") if loader != null else null
	var lines := RiverMap.lines(core.get_river_network()) if core != null else {}
	if lines.is_empty():
		return
	var ms := _map_size()
	var meters_per_px := TAU * _world_map.map.radius / maxf(ms.x, 1.0)
	var runs: Array = lines.coarse_uv if meters_per_px > RiverMap.COARSE_FROM else lines.fine_uv
	var ui_scale := MapMarkerEditor.ui_scale_for(get_viewport())
	var view := Rect2(Vector2.ZERO, canvas.size)
	for run: Dictionary in runs:
		var box: Rect2 = run.box
		var width := RiverMap.pixel_width(float(run.width), meters_per_px, ui_scale)
		if not view.grow(width).intersects(Rect2(_offset + box.position * ms, box.size * ms)):
			continue
		var uvs: PackedVector2Array = run.points
		var points := PackedVector2Array()
		points.resize(uvs.size())
		for i in uvs.size():
			points[i] = _offset + uvs[i] * ms
		canvas.draw_polyline(points, RiverMap.COLOR, width, true)


## Las sendas del mundo (TrailMap), por debajo de rótulos y marcadores: de lejos con los trazos
## gruesos y más finas, y solo los tramos cuya caja cae en el marco.
func _draw_trails(canvas: Control) -> void:
	var loader = player.get("planet")
	var core: Planet = loader.get("planet") if loader != null else null
	var lines := TrailMap.lines(core.get_trail_network()) if core != null else {}
	if lines.is_empty():
		return
	var ms := _map_size()
	var meters_per_px := TAU * _world_map.map.radius / maxf(ms.x, 1.0)
	var runs: Array = lines.coarse_uv if meters_per_px > TrailMap.COARSE_FROM else lines.fine_uv
	var width := clampf(1.0 + log(_zoom) / log(2.0) * 0.3, 1.0, 2.5) \
		* MapMarkerEditor.ui_scale_for(get_viewport())
	var view := Rect2(Vector2.ZERO, canvas.size).grow(width)
	for run: Dictionary in runs:
		var box: Rect2 = run.box
		if not view.intersects(Rect2(_offset + box.position * ms, box.size * ms)):
			continue
		var uvs: PackedVector2Array = run.points
		var points := PackedVector2Array()
		points.resize(uvs.size())
		for i in uvs.size():
			points[i] = _offset + uvs[i] * ms
		canvas.draw_polyline(points, TrailMap.COLOR, width, true)


## Los poblados (SettlementMap): de lejos un punto, de cerca su icono, y los que el jugador conoce,
## rotulados al acercar el zoom.
func _draw_settlements(canvas: Control) -> void:
	var manager := SettlementManager.of(player.get("planet"))
	if manager == null:
		return
	var ms := _map_size()
	var meters_per_px := TAU * _world_map.map.radius / maxf(ms.x, 1.0)
	var ui_scale := MapMarkerEditor.ui_scale_for(get_viewport())
	var font := canvas.get_theme_default_font()
	var font_size := roundi(15.0 * ui_scale)
	var view := Rect2(Vector2.ZERO, canvas.size).grow(40.0 * ui_scale)
	for site: Dictionary in manager.map_sites():
		var point := _point_of_uv(WorldMapData.dir_to_uv(site.dir))
		if not view.has_point(point):
			continue
		var text: String = site.name
		if meters_per_px > SettlementMap.DOT_FROM:
			SettlementMap.dot(canvas, point, 2.5 * ui_scale, not text.is_empty())
			continue
		var size := 30.0 * ui_scale
		SettlementMap.draw(canvas, point, site.kind, size, not text.is_empty())
		if text.is_empty() or font == null or meters_per_px > SettlementMap.LABEL_FROM:
			continue
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var label_pos := point + Vector2(-width * 0.5, size * 0.5 + font_size)
		canvas.draw_string_outline(font, label_pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			font_size, roundi(4.0 * ui_scale), Color(0.02, 0.03, 0.04, 0.95))
		canvas.draw_string(font, label_pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			font_size, Color(0.95, 0.97, 1.0))


## Rotula los cuerpos de agua grandes; el umbral baja con el zoom para no amontonar nombres.
func _draw_body_labels(canvas: Control) -> void:
	var font := canvas.get_theme_default_font()
	if font == null:
		return
	var t := (_zoom - MIN_ZOOM) / (MAX_ZOOM - MIN_ZOOM)
	var threshold: float = lerpf(
		log(LABEL_AREA_AT_MIN_ZOOM), log(LABEL_AREA_AT_MAX_ZOOM), t)
	threshold = exp(threshold)

	for body in _world_map.map.bodies:
		if body.area_fraction < threshold:
			continue
		var point := _point_of_uv(WorldMapData.dir_to_uv(body.center))
		if not Rect2(Vector2.ZERO, canvas.size).grow(80.0).has_point(point):
			continue
		var text: String = body.name
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		canvas.draw_string(font, point - Vector2(width * 0.5, 0.0), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.95, 0.97, 1.0, 0.85))


## Punto del jugador más una punta de flecha con su rumbo, orientada en el plano del mapa.
func _draw_player_marker(canvas: Control) -> void:
	var uv := _player_uv()
	if uv.x < 0.0:
		return
	var point := _point_of_uv(uv)
	canvas.draw_circle(point, 8.0, Color(0.0, 0.0, 0.0, 0.55))
	canvas.draw_circle(point, 5.0, Color(1.0, 0.85, 0.25))

	var angle := _heading_on_map(uv)
	if is_nan(angle):
		return
	var tip := point + Vector2(cos(angle), sin(angle)) * 17.0
	var side := angle + PI * 0.5
	var base := point + Vector2(cos(angle), sin(angle)) * 6.0
	var wing := Vector2(cos(side), sin(side)) * 5.0
	canvas.draw_colored_polygon(
		PackedVector2Array([tip, base + wing, base - wing]), Color(1.0, 0.85, 0.25))


## Rumbo del jugador expresado como ángulo en pantalla, o NAN si no hay rumbo que dibujar. Las dos
## tangentes del equirect en ese punto son los ejes del mapa: la de u creciente apunta a la derecha
## y la de v creciente hacia abajo, así que basta proyectar el frente sobre ellas. Derivadas de
## WorldMapData.uv_to_dir.
func _heading_on_map(uv: Vector2) -> float:
	var theta := uv.y * PI
	var lon := (uv.x - 0.5) * TAU
	var right := Vector3(-sin(lon), 0.0, -cos(lon))
	var down := Vector3(cos(theta) * cos(lon), -sin(theta), -cos(theta) * sin(lon))
	var forward := player_forward(player)
	var flat := Vector2(forward.dot(right), forward.dot(down))
	# Mirando a plomo (arriba o abajo) no hay rumbo en el plano del mapa: la flecha giraría al
	# azar con el ruido de la proyección, así que mejor no dibujarla.
	if flat.length() < 0.08:
		return NAN
	return atan2(flat.y, flat.x)


## Hacia dónde mira el jugador. En vuelo libre el FreeFlightController rota LA CÁMARA y deja el
## cuerpo quieto, así que leer la base del cuerpo daba un rumbo congelado; a pie manda el cuerpo,
## que es el que gira hacia donde se anda (ver PlanetaryBody.rotate_toward_direction, +Z al frente).
static func player_forward(body: Node3D) -> Vector3:
	var camera = body.get("camera")
	if body.get("free_flight_enabled") == true and camera is Camera3D:
		return -(camera as Camera3D).global_basis.z
	return body.global_basis.z


func _update_info() -> void:
	if _world_map == null or not _world_map.is_ready():
		_info_left.text = ""
		_info_right.text = ""
		return

	var pos: Vector3 = player.global_position
	var latlon := _world_map.get_latlon(pos)
	_info_left.text = tr("MAP_INFO") % [
		WorldMapData.format_latlon(latlon),
		_world_map.get_altitude(pos),
		_describe_water(_world_map.get_water_body_at(pos), _world_map.get_water_depth_at(pos)),
		TAU * _world_map.map.radius / maxf(_map_size().x, 1.0),
	]
	if _debug_check:
		_info_left.text += "\n" + _diagnose(pos)

	if _hover_uv.x < 0.0:
		_info_right.text = ""
		_material.set_shader_parameter("highlight_body", -1)
		return

	var map := _world_map.map
	var dir := WorldMapData.uv_to_dir(_hover_uv)
	var body := map.water_body_at_dir(dir)
	# Resaltar solo lo que se distingue de un vistazo. El océano cubre tres cuartas partes del
	# planeta: teñirlo al pasar el ratón por encima es un fogonazo en medio mapa, no una ayuda.
	var highlight := -1
	if not body.is_empty() and int(body.type) >= WorldMapData.WaterType.LAKE:
		highlight = int(body.id)
	_material.set_shader_parameter("highlight_body", highlight)
	_info_right.text = "%s   ·   %s" % [
		WorldMapData.format_latlon(WorldMapData.dir_to_latlon(dir)),
		_describe_hover(body, map.depth_at_dir(dir), map.height_at_dir(dir)),
	]


## Contrasta el mapa con el terreno real bajo el jugador: sondea la vertical con un rayo de física
## y compara la altura y el veredicto tierra/agua. Separa "el mapa está mal" de "el mapa está bien
## pero un téxel son ~92 m y no puede enseñar lo que tienes delante".
func _diagnose(pos: Vector3) -> String:
	var center := _world_map.get_planet_center()
	var dir := (pos - center).normalized()
	var map_radius := _world_map.get_surface_radius(pos)
	var own_radius := pos.distance_to(center)
	# El terreno es una malla sin caras traseras: hay que sondear siempre de arriba hacia abajo.
	var query := PhysicsRayQueryParameters3D.create(
		center + dir * (maxf(own_radius, map_radius) + 400.0),
		center + dir * (minf(own_radius, map_radius) - 800.0))
	query.collision_mask = player.collision_mask
	query.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return tr("MAP_CONTRAST_NO_HIT")

	var real_radius: float = (hit.position as Vector3).distance_to(center)
	var sea := _world_map.map.sea_level_radius
	return tr("MAP_CONTRAST_INFO") % [
		map_radius - sea, real_radius - sea, map_radius - real_radius,
		tr("MAP_WATER_UPPER" if _world_map.is_water_at(pos) else "MAP_LAND_UPPER"),
		tr("MAP_WATER_UPPER" if real_radius < sea else "MAP_LAND_UPPER")]


func _describe_water(body: Dictionary, depth: float) -> String:
	if body.is_empty():
		return tr("MAP_ON_LAND")
	return tr("MAP_WATER_DEPTH") % [WorldMapData.body_name(body), maxf(depth, 0.0)]


func _describe_hover(body: Dictionary, depth: float, height: float) -> String:
	if body.is_empty():
		return tr("MAP_LAND_HEIGHT") % (height - (_world_map.map.sea_level_radius - _world_map.map.radius))
	return tr("MAP_WATER_HOVER") % [
		WorldMapData.body_name(body), body.area / 1_000_000.0, maxf(depth, 0.0), body.max_depth]
