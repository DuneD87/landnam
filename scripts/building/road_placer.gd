class_name RoadPlacer
extends Node3D

## El trazado de una calzada (B → Calzadas): con el martillo, punto a punto sobre el terreno. Enseña la
## franja de la calzada con su perfil (Road.plan: a lo largo sigue el suelo suavizado, de lado llana),
## en verde lo que vale y en rojo los tramos que no (demasiado empinados, con demasiado que cortar o
## rellenar, bajo el mar o fuera del terreno), y un panel arriba con lo que mide, los golpes de pico
## que costará y por qué no se puede.
##
## - Clic izquierdo: pone un punto donde se mira (a menos de POINT_REACH m). Otra vez en el último,
##   la termina.
## - E o Intro: termina la calzada: queda trazada (Road) para abrirla a picazos.
## - Clic derecho: quita el último punto.
## - Rueda: el ancho. Supr: quita el tramo de calzada que se mira (en rojo: RoadGuide enseña las
##   calzadas de alrededor mientras se traza); si está en medio, la calzada se parte en dos. Mayúsculas
##   + Supr: la calzada entera. Lo cavado se queda en el terreno.
## - Esc dos veces: descarta el trazado.
##
## El trazado a medias no se pierde al soltar el martillo ni al trazar otra cosa: se aparca (hold), se
## sigue viendo y se vuelve a él con el martillo en la mano (resume). Solo dura la sesión.
##
## Cada lado se mide al poner su punto (Road.sample): luego, lejos, su terreno puede no estar cargado.
## El lado hasta donde se mira se vuelve a medir según se mueve la mirada (PREVIEW_INTERVAL).

## Se emite al salir del trazado o al aparcarlo (hold).
signal finished()

## Hasta dónde de los pies se pone un punto (m): más lejos el terreno no está cargado a su detalle.
const POINT_REACH := 60.0
## El último punto, otra vez: a menos de esto (m) termina.
const CLOSE_DISTANCE := 1.2
## Alcance del rayo de la mirada (m).
const AIM_DISTANCE := 400.0
## Cada cuánto se vuelve a medir el lado hasta la mirada (s), si se ha movido más de PREVIEW_MOVE m.
const PREVIEW_INTERVAL := 0.12
const PREVIEW_MOVE := 0.4
## Lo que flota la franja sobre el perfil (m), y el poste de cada punto (m de alto).
const RIBBON_LIFT := 0.12
const POST_HEIGHT := 1.6

@export var ok_color: Color = Color(0.35, 0.9, 0.45, 0.4)
@export var bad_color: Color = Color(1.0, 0.3, 0.25, 0.45)
@export var aim_color: Color = Color(0.3, 0.8, 1.0, 0.35)
@export_flags_3d_physics var aim_collision_mask: int = 1

var _planet: Node3D
var _player: Node3D
var _camera: Camera3D
var _terrain: VoxelLodTerrain
var _active := false
## El trazado a medias, aparcado (hold): se ve, pero no recoge nada.
var _held := false
var _width := Road.DEFAULT_WIDTH
## Los puntos puestos (marco del terreno) y lo medido bajo cada lado (Road.sample).
var _points := PackedVector3Array()
var _edges: Array[Dictionary] = []
## Lo que se mira (marco del terreno) y si vale para un punto; el lado hasta ahí, medido.
var _aim := Vector3.ZERO
var _aim_ok := false
var _aim_far := false
var _preview_edge := {}
var _preview_from := Vector3.INF
var _preview_left := 0.0
## El perfil de lo puesto y de lo puesto más la mirada (Road.profile).
var _layout := {}
var _material: StandardMaterial3D
var _mesh: ImmediateMesh
var _mesh_instance: MeshInstance3D
var _hud: CanvasLayer
var _hud_root: Control
var _hud_title: Label
var _hud_stats: Label
var _hud_state: Label
var _hud_hint: Label


func _ready() -> void:
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.vertex_color_use_as_albedo = true
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.no_depth_test = true
	_material.render_priority = 5
	_mesh = ImmediateMesh.new()
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "RoadGhost"
	_mesh_instance.mesh = _mesh
	_mesh_instance.material_override = _material
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh_instance.top_level = true
	_mesh_instance.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_mesh_instance.visible = false
	add_child(_mesh_instance)


## Si se está trazando (con un trazado a medias aparcado, no: has_draft).
func is_active() -> bool:
	return _active and not _held


## Si hay un trazado, a medias o aparcado.
func has_draft() -> bool:
	return _active


## Los puntos puestos.
func point_count() -> int:
	return _points.size()


## Empieza a trazar una calzada de [road_width] m en [planet] (con voxel_terrain).
func begin(planet: Node3D, player: Node3D, camera: Camera3D, road_width: float) -> void:
	if _active and planet == _planet and is_instance_valid(_terrain):
		# Un trazado a medias: sigue con él, con el ancho nuevo.
		_player = player
		_camera = camera
		_held = false
		_show_hud()
		change_width(roundi((road_width - _width) / Road.WIDTH_STEP))
		update_aim()
		return
	_terrain = planet.get("voxel_terrain") as VoxelLodTerrain if planet != null else null
	if _terrain == null or player == null or camera == null:
		return
	_planet = planet
	_player = player
	_camera = camera
	_width = clampf(snappedf(road_width, Road.WIDTH_STEP), Road.WIDTH_LIMITS.x, Road.WIDTH_LIMITS.y)
	_points = PackedVector3Array()
	_edges.clear()
	_preview_edge = {}
	_preview_from = Vector3.INF
	_layout = {}
	_active = true
	_held = false
	_mesh_instance.visible = true
	_show_hud()
	update_aim()


func cancel() -> void:
	if _active:
		_end()


## Aparca el trazado a medias (al soltar el martillo, o al trazar otra cosa): se sigue viendo, sin la
## mirada, pero no recoge nada hasta resume(). Solo se pierde con cancel() (Esc dos veces).
func hold() -> void:
	if not _active or _held:
		return
	_held = true
	_aim_ok = false
	_preview_edge = {}
	_preview_from = Vector3.INF
	_relayout()
	_draw()
	if _hud != null:
		_hud.visible = false
	finished.emit()


## Vuelve al trazado aparcado (hold).
func resume() -> void:
	if not _active or not _held:
		return
	_held = false
	_show_hud()
	update_aim()


func _end() -> void:
	_active = false
	_held = false
	_points = PackedVector3Array()
	_edges.clear()
	_layout = {}
	_mesh.clear_surfaces()
	_mesh_instance.visible = false
	if _hud != null:
		_hud.visible = false
	finished.emit()


## Cada fotograma: lo que se mira, el lado hasta ahí (cada PREVIEW_INTERVAL) y la franja.
func update_aim() -> void:
	if not _active or not is_instance_valid(_terrain):
		return
	if _held:
		_mesh_instance.global_transform = _terrain.global_transform
		return
	if _camera == null or not _camera.current:
		return
	var hit := _aim_hit()
	_aim_ok = not hit.is_empty() and hit.collider is VoxelLodTerrain
	_aim_far = false
	if _aim_ok:
		_aim = _terrain.to_local(hit.position)
		_aim_far = (hit.position as Vector3).distance_to(_player.global_position) > POINT_REACH
	_preview_left -= get_process_delta_time()
	if not _points.is_empty() and _aim_ok and _preview_left <= 0.0 \
			and _aim.distance_to(_preview_from) > PREVIEW_MOVE:
		_preview_left = PREVIEW_INTERVAL
		_preview_from = _aim
		_preview_edge = Road.sample(_terrain, _points[_points.size() - 1], _aim, _width)
		_relayout()
	elif (_points.is_empty() or not _aim_ok) and not _preview_edge.is_empty():
		_preview_edge = {}
		_preview_from = Vector3.INF
		_relayout()
	_draw()
	_refresh_hud()


## Clic izquierdo: un punto donde se mira; en el último, termina. Devuelve lo que avisar ("" nada).
func click() -> String:
	if not _active:
		return ""
	if not _aim_ok:
		return tr("ROAD_PLACE_GROUND")
	if not _points.is_empty() and _aim.distance_to(_points[_points.size() - 1]) < CLOSE_DISTANCE:
		return confirm()
	if _aim_far:
		return tr("ROAD_PLACE_FAR")
	if not _points.is_empty():
		_edges.append(Road.sample(_terrain, _points[_points.size() - 1], _aim, _width))
	_points.append(_aim)
	_preview_edge = {}
	_preview_from = Vector3.INF
	_relayout()
	return ""


## Clic derecho: quita el último punto; sin puntos, nada (se sale con Esc dos veces).
func undo() -> void:
	if not _active:
		return
	if _points.is_empty():
		return
	_points.remove_at(_points.size() - 1)
	if not _edges.is_empty():
		_edges.pop_back()
	_preview_from = Vector3.INF
	_relayout()


## La rueda: el ancho, de Road.WIDTH_STEP en Road.WIDTH_STEP. Vuelve a medir los lados que tengan el
## terreno cargado (los demás se quedan como estaban).
func change_width(steps: int) -> void:
	if not _active:
		return
	var width := clampf(_width + steps * Road.WIDTH_STEP, Road.WIDTH_LIMITS.x, Road.WIDTH_LIMITS.y)
	if is_equal_approx(width, _width):
		return
	_width = width
	for i in _edges.size():
		var edge := Road.sample(_terrain, _points[i], _points[i + 1], _width)
		if not (edge.missing as PackedByteArray).has(1):
			_edges[i] = edge
	_preview_from = Vector3.INF
	_relayout()


## E o Intro: deja la calzada trazada (Road). Devuelve por qué no se puede ("" si se ha trazado).
func confirm() -> String:
	if not _active:
		return ""
	if _points.size() < 2:
		return tr("ROAD_PLACE_POINTS")
	var layout := Road.profile(_edges, _width, _sea_radius())
	var problem := _first_problem(layout)
	if problem != Road.Problem.NONE:
		return problem_text(problem)
	var road := Road.create(_planet, layout, _width)
	if BuildingSystem.free_build:
		road.complete_all()
	print("[RoadPlacer] Calzada de %.0f m y %d tramos (%d golpes)" % [layout.length, road.pieces(), layout.hits])
	_end()
	return ""


## El tramo de calzada que se mira (Road.aimed): [Road, tramo] o []. La franja de una muralla no: es de
## la muralla (se quita trazando murallas).
func aimed_piece() -> Array:
	if not _active or not _aim_ok:
		return []
	var spot := Road.aimed(get_tree(), _terrain.to_global(_aim))
	if not spot.is_empty() and (spot[0] as Road).wall_id != "":
		return []
	return spot


## Supr: quita el tramo que se mira (la calzada se parte en dos si está en medio) o, con [whole], la
## calzada entera; lo cavado se queda en el terreno. Devuelve &"piece", &"road" o &"" si no se mira
## ninguna.
func remove_aimed(whole: bool) -> StringName:
	var spot := aimed_piece()
	if spot.is_empty():
		return &""
	var road := spot[0] as Road
	if whole:
		road.queue_free()
		return &"road"
	road.remove_piece(int(spot[1]))
	return &"piece"


func _relayout() -> void:
	var edges := _edges.duplicate()
	if not _preview_edge.is_empty():
		edges.append(_preview_edge)
	_layout = Road.profile(edges, _width, _sea_radius()) if not edges.is_empty() else {}


func _sea_radius() -> float:
	var info: Planet = _planet.get("planet") as Planet if _planet != null else null
	return info.radius - info.water_radius if info != null and info.has_water else 0.0


static func _first_problem(layout: Dictionary) -> Road.Problem:
	for value in layout.get("problems", PackedInt32Array()):
		if value != Road.Problem.NONE:
			return value as Road.Problem
	return Road.Problem.NONE


static func problem_text(problem: Road.Problem) -> String:
	match problem:
		Road.Problem.NOT_GROUND:
			return TranslationServer.translate("ROAD_PLACE_GROUND")
		Road.Problem.TOO_STEEP:
			return TranslationServer.translate("ROAD_PLACE_STEEP") % roundi(Road.MAX_GRADE * 100.0)
		Road.Problem.TOO_DEEP:
			return TranslationServer.translate("ROAD_PLACE_DEEP") % ItemTrait.number(Road.MAX_CUT)
		Road.Problem.IN_WATER:
			return TranslationServer.translate("ROAD_PLACE_WATER")
		Road.Problem.TOO_LONG:
			return TranslationServer.translate("ROAD_PLACE_LONG") % roundi(Road.MAX_LENGTH)
	return ""


# --- Lo que se ve ---------------------------------------------------------------------------------

## La franja de los tramos (verde o roja), un poste en cada punto y un aro donde se mira.
func _draw() -> void:
	_mesh.clear_surfaces()
	var to_world := _terrain.global_transform
	_mesh_instance.global_transform = to_world
	var nodes: PackedVector3Array = _layout.get("nodes", PackedVector3Array())
	var problems: PackedInt32Array = _layout.get("problems", PackedInt32Array())
	var half := _width * 0.5
	if nodes.size() >= 2:
		_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for k in nodes.size() - 1:
			var a := nodes[k]
			var b := nodes[k + 1]
			var up_a := a.normalized()
			var up_b := b.normalized()
			var across := (b - a).cross((up_a + up_b) * 0.5).normalized() * half
			var color := ok_color if k >= problems.size() or problems[k] == Road.Problem.NONE else bad_color
			var a0 := a - across + up_a * RIBBON_LIFT
			var a1 := a + across + up_a * RIBBON_LIFT
			var b0 := b - across + up_b * RIBBON_LIFT
			var b1 := b + across + up_b * RIBBON_LIFT
			for v: Vector3 in [a0, a1, b1, a0, b1, b0]:
				_mesh.surface_set_color(color)
				_mesh.surface_add_vertex(v)
		_mesh.surface_end()
	if not _points.is_empty() or _aim_ok:
		_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		for p in _points:
			var up := p.normalized()
			_mesh.surface_set_color(Color(ok_color, 0.9))
			_mesh.surface_add_vertex(p)
			_mesh.surface_set_color(Color(ok_color, 0.9))
			_mesh.surface_add_vertex(p + up * POST_HEIGHT)
		if _aim_ok:
			# Un aro del ancho de la calzada donde iría el punto.
			var up := _aim.normalized()
			var x := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
			var z := x.cross(up)
			var color := bad_color if _aim_far else aim_color
			color.a = 0.9
			for i in 24:
				for j in 2:
					var angle := TAU * float(i + j) / 24.0
					_mesh.surface_set_color(color)
					_mesh.surface_add_vertex(_aim + (x * cos(angle) + z * sin(angle)) * half + up * RIBBON_LIFT)
		_mesh.surface_end()


# --- Panel ----------------------------------------------------------------------------------------

func _show_hud() -> void:
	if _hud == null:
		_build_hud()
	var ui_scale := GameTheme.scale_for(get_viewport())
	_hud_root.theme = GameTheme.build(ui_scale)
	_hud_hint.custom_minimum_size.x = 640.0 * ui_scale
	_hud.visible = true
	_refresh_hud()


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 9
	add_child(_hud)
	_hud_root = Control.new()
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_hud_root)
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"Card"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.offset_top = 24.0
	_hud_root.add_child(panel)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(column)
	_hud_title = Label.new()
	_hud_title.theme_type_variation = &"HeaderLabel"
	_hud_title.text = "ROAD_SITE_NAME"
	_hud_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_hud_title)
	_hud_stats = Label.new()
	_hud_stats.theme_type_variation = &"StatLabel"
	_hud_stats.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_hud_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_hud_stats)
	_hud_state = Label.new()
	_hud_state.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_hud_state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_hud_state)
	_hud_hint = Label.new()
	_hud_hint.theme_type_variation = &"HintLabel"
	_hud_hint.text = "ROAD_PLACE_HINT"
	_hud_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hud_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_hud_hint)


func _refresh_hud() -> void:
	if _hud == null or not _hud.visible:
		return
	var length := float(_layout.get("length", 0.0))
	var pieces := (_layout.get("problems", PackedInt32Array()) as PackedInt32Array).size()
	_hud_stats.text = tr("ROAD_PLACE_STATS") % [ItemTrait.number(snappedf(length, 1.0)),
		ItemTrait.number(_width), pieces, int(_layout.get("hits", 0))]
	var problem := _first_problem(_layout)
	if problem != Road.Problem.NONE:
		_hud_state.text = problem_text(problem)
	elif _aim_far:
		_hud_state.text = tr("ROAD_PLACE_FAR")
	elif _points.size() + (1 if not _preview_edge.is_empty() else 0) < 2:
		_hud_state.text = tr("ROAD_PLACE_START")
	else:
		_hud_state.text = tr("ROAD_PLACE_READY")
	var bad := problem != Road.Problem.NONE or _aim_far
	_hud_state.theme_type_variation = &"WorseLabel" if bad else &"BetterLabel"


## Lo que se mira desde el centro de la pantalla: {"position", "collider"} o {}.
func _aim_hit() -> Dictionary:
	var screen_center := get_viewport().get_visible_rect().size * 0.5
	var origin := _camera.project_ray_origin(screen_center)
	var dir := _camera.project_ray_normal(screen_center)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * AIM_DISTANCE)
	query.collision_mask = aim_collision_mask
	if _player is CollisionObject3D:
		query.exclude = [(_player as CollisionObject3D).get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)
