class_name WallPlacer
extends Node3D

## El trazado de una muralla (B → Murallas): con el martillo, punto a punto sobre el terreno, como una
## calzada (RoadPlacer). Enseña la franja que habrá que abrir a pico (en verde lo que vale y en rojo lo
## que no), el muro encima (la cara de fuera, con su parapeto: así se ve qué lado queda fuera), una torre
## en cada punto que la lleva y el portón; y un panel arriba con lo que mide, los golpes de pico y la
## piedra que costará y por qué no se puede (WallDesign.plan).
##
## - Clic izquierdo: pone un punto donde se mira (a menos de POINT_REACH m). En el primero (con tres o
##   más), cierra el recinto; en el último, termina la muralla abierta.
## - E o Intro: la deja trazada (Wall: su terreno, que se abre a pico, y sus obras).
## - Clic derecho: quita el último punto (cerrada, la vuelve a abrir).
## - T: quita o pone la torre del punto que se mira (salen todos con torre).
## - P: pone el portón en el lado que se mira, donde se mira (uno por lado); otra vez, lo quita.
## - O: pone un postigo (una puerta pequeña que atraviesa el lienzo) donde se mira; otra vez, lo quita.
## - F: en una muralla abierta, el parapeto al otro lado (un recinto lo lleva siempre hacia fuera).
## - Rueda: el alto del muro (de piso en piso). Supr: quita la muralla trazada que se mira (su terreno y
##   sus obras sin acabar; lo levantado se queda).
## - Esc dos veces: descarta el trazado.
##
## El trazado a medias no se pierde al soltar el martillo ni al trazar otra cosa: se aparca (hold), se
## sigue viendo y se vuelve a él con el martillo en la mano (resume). Solo dura la sesión.
##
## Reformar una muralla ya trazada (R mirándola, antes de poner ningún punto: begin_edit): su trazado
## vuelve con sus puntos, sus torres, sus portones y sus postigos, y solo se cambian esos (T, P y O). Lo
## que se quita sale en rojo. E la reforma (Wall.apply_edit): lo que sobra se derriba al momento y lo que
## valía va a la mochila; lo nuevo sale como obras.
##
## Cada lado se mide al poner su punto (Road.sample): luego, lejos, su terreno puede no estar cargado.

## Se emite al salir del trazado o al aparcarlo (hold).
signal finished()

## Hasta dónde de los pies se pone un punto (m).
const POINT_REACH := 60.0
## El primer o el último punto, otra vez: a menos de esto (m) cierra o termina.
const CLOSE_DISTANCE := 2.0
## Lo que se aparta lo que se mira de un punto (T) o del eje de un lado (P) para tocarlo (m).
const PICK_DISTANCE := 5.0
const AIM_DISTANCE := 400.0
const PREVIEW_INTERVAL := 0.12
const PREVIEW_MOVE := 0.4
const RIBBON_LIFT := 0.12
const POST_HEIGHT := 1.6

@export var ok_color: Color = Color(0.35, 0.9, 0.45, 0.35)
@export var bad_color: Color = Color(1.0, 0.3, 0.25, 0.45)
@export var aim_color: Color = Color(0.3, 0.8, 1.0, 0.35)
@export var wall_color: Color = Color(0.85, 0.9, 1.0, 0.16)
@export var gate_color: Color = Color(1.0, 0.8, 0.35, 0.35)
@export_flags_3d_physics var aim_collision_mask: int = 1

var _planet: Node3D
var _player: Node3D
var _camera: Camera3D
var _terrain: VoxelLodTerrain
var _active := false
## El trazado a medias, aparcado (hold): se ve, pero no recoge nada.
var _held := false
var _design := {}
## Los puntos puestos (marco del terreno), si lleva torre cada uno, lo medido bajo cada lado
## (Road.sample), el lado que cierra el recinto (o {}), el portón de cada lado (lado → m desde su
## principio) y si el parapeto va al otro lado.
var _points := PackedVector3Array()
var _towers := PackedByteArray()
var _edges: Array[Dictionary] = []
var _closing := {}
var _gates := {}
var _flip := false
## Las medidas del menú (WallBuildPanel): reformando, las de la muralla son las suyas, pero un portón
## nuevo lleva el ancho y el alto de aquí.
var _menu_design := {}
## Los postigos de cada lado (lado → [m desde su principio]).
var _posterns := {}
## Reformando: la muralla, lo que tenía (lo que sale de WallDesign.plan con su trazado, para ver lo que se
## quita) y sus torres, portones y postigos de antes (para contar los cambios).
var _editing: Wall = null
var _edit_base := {}
var _edit_from := {}
var _aim := Vector3.ZERO
var _aim_ok := false
var _aim_far := false
var _preview_edge := {}
var _preview_from := Vector3.INF
var _preview_left := 0.0
## Lo que sale de lo puesto y de la mirada (WallDesign.plan) y con cuántos puntos se hizo.
var _layout := {}
var _layout_points := PackedVector3Array()
var _material: StandardMaterial3D
var _mesh: ImmediateMesh
var _mesh_instance: MeshInstance3D
var _hud: CanvasLayer
var _hud_root: Control
var _hud_title: Label
var _hud_stats: Label
var _hud_cost: Label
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
	_mesh_instance.name = "WallGhost"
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


func point_count() -> int:
	return _points.size()


func is_closed() -> bool:
	return not _closing.is_empty()


## Empieza a trazar una muralla de medidas [design] (WallDesign) en [planet] (con voxel_terrain). Con
## un trazado a medias en el mismo planeta, sigue con él, con las medidas nuevas.
func begin(planet: Node3D, player: Node3D, camera: Camera3D, design: Dictionary) -> void:
	_menu_design = WallDesign.normalize(design)
	if _active and planet == _planet and is_instance_valid(_terrain):
		_player = player
		_camera = camera
		if _editing == null:
			_design = WallDesign.normalize(design)
		# Los portones puestos en este trazado (reformando, los nuevos) toman las medidas nuevas.
		for s: int in _gates:
			var from: Dictionary = _edit_from.get("gates", {})
			if _editing == null or not WallDesign.same_gate(from.get(s), _gates[s]):
				_gates[s] = _gate_entry(WallDesign.gate_at(_gates[s]))
		_held = false
		_preview_from = Vector3.INF
		_relayout()
		_show_hud()
		update_aim()
		return
	_terrain = planet.get("voxel_terrain") as VoxelLodTerrain if planet != null else null
	if _terrain == null or player == null or camera == null:
		return
	_planet = planet
	_player = player
	_camera = camera
	_design = WallDesign.normalize(design)
	_points = PackedVector3Array()
	_towers = PackedByteArray()
	_edges.clear()
	_closing = {}
	_gates = {}
	_posterns = {}
	_flip = false
	_editing = null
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
	_towers = PackedByteArray()
	_edges.clear()
	_closing = {}
	_gates = {}
	_posterns = {}
	_editing = null
	_edit_base = {}
	_edit_from = {}
	_layout = {}
	_mesh.clear_surfaces()
	_mesh_instance.visible = false
	if _hud != null:
		_hud.visible = false
	finished.emit()


## Cada fotograma: lo que se mira, el lado hasta ahí (cada PREVIEW_INTERVAL) y la vista. Aparcado,
## solo sigue al terreno (el origen flotante lo mueve).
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
	var open := _closing.is_empty() and _editing == null
	if open and not _points.is_empty() and _aim_ok and _preview_left <= 0.0 \
			and _aim.distance_to(_preview_from) > PREVIEW_MOVE:
		_preview_left = PREVIEW_INTERVAL
		_preview_from = _aim
		_preview_edge = Road.sample(_terrain, _points[_points.size() - 1], _aim, WallDesign.strip_width(_design))
		_relayout()
	elif (not open or _points.is_empty() or not _aim_ok) and not _preview_edge.is_empty():
		_preview_edge = {}
		_preview_from = Vector3.INF
		_relayout()
	elif _layout.is_empty() and not _points.is_empty():
		_relayout()
	_draw()
	_refresh_hud()


## Clic izquierdo: un punto donde se mira; en el primero, cierra el recinto; en el último, termina.
## Devuelve lo que avisar ("" nada).
func click() -> String:
	if not _active:
		return ""
	if _editing != null:
		return tr("WALL_EDIT_FIXED")
	if not _closing.is_empty():
		return confirm()
	if not _aim_ok:
		return tr("ROAD_PLACE_GROUND")
	var width := WallDesign.strip_width(_design)
	if _points.size() >= 3 and _aim.distance_to(_points[0]) < CLOSE_DISTANCE:
		_closing = Road.sample(_terrain, _points[_points.size() - 1], _points[0], width)
		_preview_edge = {}
		_relayout()
		return tr("WALL_PLACE_CLOSED")
	if _points.size() >= 2 and _aim.distance_to(_points[_points.size() - 1]) < CLOSE_DISTANCE:
		return confirm()
	if _aim_far:
		return tr("ROAD_PLACE_FAR")
	if not _points.is_empty():
		_edges.append(Road.sample(_terrain, _points[_points.size() - 1], _aim, width))
	_points.append(_aim)
	_towers.append(1)
	_preview_edge = {}
	_preview_from = Vector3.INF
	_relayout()
	return ""


## Clic derecho: quita el último punto (cerrada, la vuelve a abrir); sin puntos, nada (se sale con Esc
## dos veces).
func undo() -> void:
	if not _active or _editing != null:
		return
	if not _closing.is_empty():
		_closing = {}
		_gates.erase(_points.size() - 1)
		_posterns.erase(_points.size() - 1)
		_preview_from = Vector3.INF
		_relayout()
		return
	if _points.is_empty():
		return
	_points.remove_at(_points.size() - 1)
	_towers.remove_at(_towers.size() - 1)
	if not _edges.is_empty():
		_edges.pop_back()
		_gates.erase(_edges.size())
		_posterns.erase(_edges.size())
	_preview_from = Vector3.INF
	_relayout()


## T: quita o pone la torre del punto que se mira. Devuelve lo que avisar.
func toggle_tower() -> String:
	var i := _aimed_point()
	if i < 0:
		return tr("WALL_PLACE_NO_POINT")
	_towers[i] = 0 if _towers[i] == 1 else 1
	_relayout()
	return tr("WALL_TOWER_ON") if _towers[i] == 1 else tr("WALL_TOWER_OFF")


## P: pone el portón en el lado que se mira, donde se mira; si ya lo tiene, lo quita.
func toggle_gate() -> String:
	var spot := _aimed_side()
	if spot.is_empty():
		return tr("WALL_PLACE_NO_SIDE")
	var s: int = spot[0]
	if _gates.has(s):
		_gates.erase(s)
		_relayout()
		return tr("WALL_GATE_OFF")
	_gates[s] = _gate_entry(float(spot[1]))
	_relayout()
	var gate := WallDesign.gate_design(_design, _gates[s])
	return tr("WALL_GATE_ON") % [int(gate.gate_width), int(gate.gate_height)]


## Un portón a [at] m del principio de su lado con el ancho y el alto del menú (dentro de lo que admite el
## muro).
func _gate_entry(at: float) -> Dictionary:
	var gate := WallDesign.gate_design(_design, {"width": int(_menu_design.get("gate_width", _design.gate_width)),
		"height": int(_menu_design.get("gate_height", _design.gate_height))})
	return {"at": at, "width": int(gate.gate_width), "height": int(gate.gate_height)}


## O: pone un postigo en el lado que se mira, donde se mira; si ya hay uno ahí cerca, lo quita.
func toggle_postern() -> String:
	var spot := _aimed_side()
	if spot.is_empty():
		return tr("WALL_PLACE_NO_SIDE")
	var s: int = spot[0]
	var at := float(spot[1])
	var marks: Array = (_posterns.get(s, []) as Array).duplicate()
	for m in marks.size():
		if absf(float(marks[m]) - at) < WallDesign.POSTERN_GAP * 0.5:
			marks.remove_at(m)
			if marks.is_empty():
				_posterns.erase(s)
			else:
				_posterns[s] = marks
			_relayout()
			return tr("WALL_POSTERN_OFF")
	marks.append(at)
	_posterns[s] = marks
	_relayout()
	return tr("WALL_POSTERN_ON")


## F: el parapeto al otro lado (solo en una muralla abierta).
func flip() -> String:
	if _editing != null:
		return tr("WALL_EDIT_FIXED")
	if not _closing.is_empty():
		return tr("WALL_FLIP_CLOSED")
	_flip = not _flip
	_relayout()
	return tr("WALL_FLIPPED")


## La rueda: el alto del muro, de piso en piso.
func change_height(steps: int) -> void:
	if not _active or _editing != null:
		return
	var floors := clampi(int(_design.floors) + steps, WallDesign.FLOORS.x, WallDesign.FLOORS.y)
	if floors == int(_design.floors):
		return
	_design.floors = floors
	_design = WallDesign.normalize(_design)
	_relayout()


## E o Intro: deja la muralla trazada (Wall). Devuelve por qué no se puede ("" si se ha trazado).
func confirm() -> String:
	if not _active:
		return ""
	if _editing != null:
		return _confirm_edit()
	if _points.size() < 2:
		return tr("ROAD_PLACE_POINTS")
	var edges := _edges.duplicate()
	if not _closing.is_empty():
		edges.append(_closing)
	var layout := WallDesign.plan(_terrain, _points, edges, not _closing.is_empty(), _towers, _gates, _flip,
		_design, _sea_radius(), true, _posterns)
	if int(layout.problem) != WallDesign.Problem.NONE:
		_layout = layout
		_layout_points = _points.duplicate()
		return problem_text(int(layout.problem), layout)
	var wall := Wall.create(_planet, layout, _points, not _closing.is_empty(), {"edges": edges,
		"towers": _towers.duplicate(), "gates": _gates.duplicate(true), "posterns": _posterns.duplicate(true),
		"flip": _flip})
	print("[WallPlacer] Muralla de %.0f m: %d obras, %d golpes de pico, %d piedras" % [layout.length,
		wall.parts.size(), int(layout.hits), int(layout.stones)])
	_end()
	return ""


## R: reformar la muralla que se mira (sus obras o su terreno). Solo con el trazado vacío. Devuelve lo que
## avisar.
func edit_aimed() -> String:
	if not _active or _held:
		return ""
	if _editing != null:
		return tr("WALL_EDIT_ALREADY")
	if not _points.is_empty():
		return tr("WALL_EDIT_BUSY")
	var wall: Wall = null
	var hit := _aim_hit()
	if not hit.is_empty():
		var node := hit.collider as Node
		var id := ""
		if node != null and node.has_meta("grid_id"):
			id = str(node.get_meta("grid_id"))
		elif node != null and node.get_parent() != null and node.get_parent().has_meta("grid_id"):
			id = str(node.get_parent().get_meta("grid_id"))
		if id != "":
			wall = Wall.of_grid(id)
		if wall == null:
			wall = Wall.at(get_tree(), hit.position)
	if wall == null or wall.get_parent() != _planet:
		return tr("WALL_EDIT_NONE")
	return begin_edit(wall)


## Empieza a reformar [wall]: su trazado, con sus puntos, sus torres, sus portones y sus postigos.
func begin_edit(wall: Wall) -> String:
	var trace := wall.trace()
	var edges: Array[Dictionary] = []
	for edge: Dictionary in trace.edges:
		edges.append(edge)
	if edges.is_empty():
		return tr("WALL_EDIT_NONE")
	_editing = wall
	_design = WallDesign.normalize(wall.design)
	_points = wall.vertices.duplicate()
	_towers = (trace.towers as PackedByteArray).duplicate()
	_towers.resize(_points.size())
	_edges.clear()
	_closing = {}
	for i in edges.size():
		if wall.closed and i == edges.size() - 1:
			_closing = edges[i]
		else:
			_edges.append(edges[i])
	_gates = (trace.gates as Dictionary).duplicate(true)
	_posterns = (trace.posterns as Dictionary).duplicate(true)
	_flip = bool(trace.flip)
	_preview_edge = {}
	_preview_from = Vector3.INF
	_edit_base = WallDesign.plan(_terrain, _points, edges, wall.closed, _towers, _gates, _flip, _design,
		_sea_radius(), false, _posterns)
	_edit_from = {"towers": _towers.duplicate(), "gates": _gates.duplicate(true), "posterns": _posterns.duplicate(true)}
	_relayout()
	_show_hud()
	return tr("WALL_EDIT_BEGIN")


## Si se está reformando una muralla (y no trazando una nueva).
func is_editing() -> bool:
	return _active and _editing != null


## E reformando: la reforma (Wall.apply_edit). Lo que vale lo derribado va a la mochila. Devuelve lo que
## avisar.
func _confirm_edit() -> String:
	if not is_instance_valid(_editing) or _editing.is_queued_for_deletion():
		_end()
		return tr("WALL_EDIT_GONE")
	if _edit_changes() == PackedInt32Array([0, 0, 0, 0, 0, 0]):
		_end()
		return tr("WALL_EDIT_NOTHING")
	var result := _editing.apply_edit(_towers, _gates, _posterns, _sea_radius())
	var problem := int(result.problem)
	if problem != WallDesign.Problem.NONE:
		if not (result.layout as Dictionary).is_empty():
			_layout = result.layout
			_layout.problem = problem
		return problem_text(problem, _layout)
	var refund: Dictionary = result.refund
	if not refund.is_empty() and _player != null:
		var down: Variant = _player.get("gravity_direction")
		BuildCost.give(refund, _player.get("inventory") as Inventory, _player,
			down if down is Vector3 else Vector3.DOWN)
	_end()
	var back := BuildCost.describe(refund) if not refund.is_empty() else tr("WALL_EDITED_NOTHING_BACK")
	return tr("WALL_EDITED") % [int(result.works), back]


## Lo que cambia la reforma: [torres puestas, quitadas, portones puestos, quitados, postigos puestos,
## quitados].
func _edit_changes() -> PackedInt32Array:
	var out := PackedInt32Array([0, 0, 0, 0, 0, 0])
	if _edit_from.is_empty():
		return out
	var towers_from: PackedByteArray = _edit_from.towers
	for i in _towers.size():
		var had := i < towers_from.size() and towers_from[i] == 1
		if _towers[i] == 1 and not had:
			out[0] += 1
		elif _towers[i] == 0 and had:
			out[1] += 1
	var gates_from: Dictionary = _edit_from.gates
	for s: int in _gates:
		if not WallDesign.same_gate(gates_from.get(s), _gates[s]):
			out[2] += 1
	for s: int in gates_from:
		if not WallDesign.same_gate(gates_from[s], _gates.get(s)):
			out[3] += 1
	var posterns_from: Dictionary = _edit_from.posterns
	for s: int in _posterns:
		for at: float in _posterns[s]:
			if not (posterns_from.get(s, []) as Array).has(at):
				out[4] += 1
	for s: int in posterns_from:
		for at: float in posterns_from[s]:
			if not (_posterns.get(s, []) as Array).has(at):
				out[5] += 1
	return out


## El tramo de terreno de muralla que se mira (Road.aimed, solo de murallas): [Road, tramo] o [].
func aimed_piece() -> Array:
	if not _active or not _aim_ok:
		return []
	var spot := Road.aimed(get_tree(), _terrain.to_global(_aim))
	if spot.is_empty() or (spot[0] as Road).wall_id == "":
		return []
	return spot


## Supr: quita la muralla trazada que se mira. Devuelve lo que se le había aportado a sus obras (vuelve a
## quien la quita) o null si no se mira ninguna.
func remove_aimed() -> Variant:
	if _editing != null:
		return null
	var spot := aimed_piece()
	if spot.is_empty():
		return null
	var wall := Wall.of(get_tree(), (spot[0] as Road).wall_id)
	if wall == null:
		# Una franja suelta (su muralla ya no está): se va ella.
		(spot[0] as Road).queue_free()
		return {}
	return wall.dismantle()


## El punto puesto más cerca de lo que se mira (a menos de PICK_DISTANCE m), o -1.
func _aimed_point() -> int:
	if not _aim_ok:
		return -1
	var best := -1
	var best_d := PICK_DISTANCE
	for i in _points.size():
		var d := _aim.distance_to(_points[i])
		if d < best_d:
			best = i
			best_d = d
	return best


## El lado que se mira (a menos de PICK_DISTANCE m de su eje) y dónde (m desde su principio): [lado, m]
## o [].
func _aimed_side() -> Array:
	if not _aim_ok:
		return []
	var n := _points.size()
	var count := _edges.size() + (1 if not _closing.is_empty() else 0)
	var best: Array = []
	var best_d := PICK_DISTANCE
	for s in count:
		var a := _points[s]
		var b := _points[(s + 1) % n]
		var on := Geometry3D.get_closest_point_to_segment(_aim, a, b)
		var up := on.normalized()
		var off := _aim - on
		var d := (off - up * off.dot(up)).length()
		if d < best_d:
			var flat := (b - a) - up * (b - a).dot(up)
			var along := (on - a) - up * (on - a).dot(up)
			best = [s, along.length() if flat.length() > 0.0 else 0.0]
			best_d = d
	return best


func _relayout() -> void:
	var points := _points.duplicate()
	var towers := _towers.duplicate()
	var edges := _edges.duplicate()
	if not _closing.is_empty():
		edges.append(_closing)
	elif not _preview_edge.is_empty():
		edges.append(_preview_edge)
		points.append(_aim)
		towers.append(1)
	if edges.is_empty():
		_layout = {}
		_layout_points = points
		return
	_layout = WallDesign.plan(_terrain, points, edges, not _closing.is_empty(), towers, _gates, _flip, _design,
		_sea_radius(), false, _posterns)
	if _editing != null and is_instance_valid(_editing):
		_layout.problem = _editing.edit_problem(_layout)
	_layout_points = points


func _sea_radius() -> float:
	var info: Planet = _planet.get("planet") as Planet if _planet != null else null
	return info.radius - info.water_radius if info != null and info.has_water else 0.0


static func problem_text(problem: int, layout := {}) -> String:
	match problem:
		WallDesign.Problem.NOT_GROUND:
			return TranslationServer.translate("ROAD_PLACE_GROUND")
		WallDesign.Problem.TOO_STEEP:
			return TranslationServer.translate("WALL_PLACE_STEEP") % roundi(Road.MAX_GRADE * 100.0)
		WallDesign.Problem.TOO_DEEP:
			return TranslationServer.translate("ROAD_PLACE_DEEP") % ItemTrait.number(Road.MAX_CUT)
		WallDesign.Problem.IN_WATER:
			return TranslationServer.translate("ROAD_PLACE_WATER")
		WallDesign.Problem.SIDE_LONG:
			return TranslationServer.translate("WALL_PLACE_LONG") % roundi(WallDesign.MAX_SIDE)
		WallDesign.Problem.SIDE_SHORT:
			return TranslationServer.translate("WALL_PLACE_SHORT")
		WallDesign.Problem.GATE_ROOM:
			var room: Vector2 = layout.get("gate_room", Vector2.ZERO)
			return TranslationServer.translate("WALL_PLACE_GATE_ROOM") % [ceili(room.x), floori(room.y)]
		WallDesign.Problem.POSTERN_ROOM:
			return TranslationServer.translate("WALL_PLACE_POSTERN_ROOM") % [ItemTrait.number(WallDesign.POSTERN_MARGIN),
				ItemTrait.number(WallDesign.POSTERN_GAP)]
	return ""


# --- Lo que se ve ---------------------------------------------------------------------------------

## La franja de cada lado (verde o roja), la cara de fuera del muro con su parapeto, el portón, las torres
## (su planta abajo y arriba, con aristas), un poste en cada punto sin torre y un aro donde se mira.
func _draw() -> void:
	_mesh.clear_surfaces()
	_mesh_instance.global_transform = _terrain.global_transform
	var tall := WallDesign.height(_design) + WallDesign.FLOOR_LIFT
	var half_t := int(_design.thickness) * 0.5
	var half_strip := WallDesign.strip_width(_design) * 0.5
	var aimed_point := _aimed_point()
	var aimed_side: Array = _aimed_side()
	var sides: Array = _layout.get("sides", [])
	var towers: Array = _layout.get("towers", [])
	var lines: Array = []
	if not sides.is_empty():
		_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for s in sides.size():
			var side: Dictionary = sides[s]
			var nodes: PackedVector3Array = side.road.nodes
			var problems: PackedInt32Array = side.road.problems
			var whole_bad := int(side.problem) != WallDesign.Problem.NONE
			var inward: Vector3 = side.inward
			for k in nodes.size() - 1:
				var a := nodes[k]
				var b := nodes[k + 1]
				var up_a := a.normalized()
				var up_b := b.normalized()
				var bad := whole_bad or (k < problems.size() and problems[k] != Road.Problem.NONE)
				var color := bad_color if bad else ok_color
				if not aimed_side.is_empty() and int(aimed_side[0]) == s:
					color = color.lightened(0.25)
				_quad(a - inward * half_strip + up_a * RIBBON_LIFT, a + inward * half_strip + up_a * RIBBON_LIFT,
					b + inward * half_strip + up_b * RIBBON_LIFT, b - inward * half_strip + up_b * RIBBON_LIFT, color)
				# La cara de fuera del muro, del suelo al parapeto (en el portón, dorada).
				var in_gate := _in_gate(side, k)
				var face := gate_color if in_gate else wall_color
				var fa := a - inward * half_t
				var fb := b - inward * half_t
				var top := tall + (WallDesign.STOREY + 1.0 if in_gate else 1.0)
				_quad(fa, fb, fb + up_b * top, fa + up_a * top, face)
				lines.append([fa + up_a * top, fb + up_b * top, Color(face, 0.8)])
				lines.append([a + inward * half_t + up_a * tall, b + inward * half_t + up_b * tall, Color(face, 0.6)])
			# Los postigos, en la cara de fuera.
			for at: float in side.get("posterns", PackedFloat32Array()):
				_door_quad(side, at, half_t, 1.0, WallDesign.POSTERN_HEIGHT, gate_color.lightened(0.3))
		# Reformando, los portones que se quitan, en rojo.
		for s in (_edit_base.get("sides", []) as Array).size():
			var old_side: Dictionary = _edit_base.sides[s]
			var gate: Dictionary = old_side.gate
			if gate.is_empty() or (s < sides.size() and not (sides[s].gate as Dictionary).is_empty()
					and is_equal_approx(float(sides[s].gate.a), float(gate.a))):
				continue
			_door_quad(old_side, (float(gate.a) + float(gate.b)) * 0.5, half_t + 0.05,
				float(gate.b) - float(gate.a), tall + WallDesign.STOREY + 1.0, bad_color)
		_mesh.surface_end()
	_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for entry: Array in lines:
		_line(entry[0], entry[1], entry[2])
	for i in _layout_points.size():
		var p := _layout_points[i]
		var up := p.normalized()
		var tower: Dictionary = towers[i] if i < towers.size() else {}
		var highlight := i == aimed_point
		if tower.is_empty():
			var color := Color(aim_color if highlight else ok_color, 0.95)
			_line(p, p + up * POST_HEIGHT, color)
			continue
		var bad := int(tower.get("problem", 0)) != WallDesign.Problem.NONE
		var color := Color(bad_color if bad else (aim_color if highlight else ok_color), 0.95)
		_tower_outline(tower, color, tall + int(_design.tower_above) * WallDesign.STOREY)
	# Reformando, las torres que se quitan, en rojo.
	var old_towers: Array = _edit_base.get("towers", [])
	for i in old_towers.size():
		var gone: Dictionary = old_towers[i]
		if not gone.is_empty() and i < _towers.size() and _towers[i] == 0:
			_tower_outline(gone, Color(bad_color, 0.95), tall + int(_design.tower_above) * WallDesign.STOREY)
	if _aim_ok:
		var up := _aim.normalized()
		var x := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
		var z := x.cross(up)
		var color := bad_color if _aim_far else aim_color
		color.a = 0.9
		for i in 24:
			var a0 := TAU * float(i) / 24.0
			var a1 := TAU * float(i + 1) / 24.0
			_line(_aim + (x * cos(a0) + z * sin(a0)) * half_strip + up * RIBBON_LIFT,
				_aim + (x * cos(a1) + z * sin(a1)) * half_strip + up * RIBBON_LIFT, color)
	_mesh.surface_end()


## Si el tramo [k] del perfil de [side] cae en su portón.
func _in_gate(side: Dictionary, k: int) -> bool:
	var gate: Dictionary = side.gate
	if gate.is_empty():
		return false
	var s: PackedFloat32Array = side.s
	var mid := (s[k] + s[k + 1]) * 0.5
	return mid >= float(gate.a) and mid <= float(gate.b)


## Un hueco de [width] × [tall] m en la cara de fuera del muro de [side], centrado a [at] m de su
## principio ([half_t]: medio grueso del muro), relleno de [color].
func _door_quad(side: Dictionary, at: float, half_t: float, width: float, tall: float, color: Color) -> void:
	var lh: float = side.length
	var up := WallDesign.axis_at(side, at).normalized()
	var forward := ((side.b as Vector3) - (side.a as Vector3))
	forward = (forward - up * forward.dot(up)).normalized()
	var inward: Vector3 = side.inward
	var points: Array[Vector3] = []
	for edge: float in [at - width * 0.5, at + width * 0.5]:
		var on := clampf(edge, 0.0, lh)
		points.append(WallDesign.axis_at(side, on).normalized() * WallDesign.profile_at(side, on)
			- inward * (half_t + 0.02) + up * WallDesign.FLOOR_LIFT)
	_quad(points[0], points[1], points[1] + up * tall, points[0] + up * tall, color)


## La planta de la torre [tower] abajo y a [tall] m, y unas aristas entre las dos.
func _tower_outline(tower: Dictionary, color: Color, tall: float) -> void:
	var placement: Transform3D = tower.placement
	var house: Dictionary = tower.design
	var outer := HouseDesign.outer_size(house)
	var size := HouseDesign.span(house)
	var ring: Array[Vector3] = []
	var center := Vector3(outer.x * 0.5, WallDesign.CELL, outer.z * 0.5)
	if str(house.shape) == "round":
		for i in 24:
			var angle := TAU * i / 24.0
			ring.append(center + Vector3(cos(angle), 0.0, sin(angle)) * size.x * 0.5)
	else:
		var h := size.x * 0.5
		for c: Vector2 in [Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, h)]:
			ring.append(center + Vector3(c.x, 0.0, c.y))
	var lift := Vector3.UP * tall
	for i in ring.size():
		var a := placement * ring[i]
		var b := placement * ring[(i + 1) % ring.size()]
		var a_top := placement * (ring[i] + lift)
		var b_top := placement * (ring[(i + 1) % ring.size()] + lift)
		_line(a, b, color)
		_line(a_top, b_top, color)
		if i % maxi(1, ring.size() / 8) == 0:
			_line(a, a_top, Color(color, color.a * 0.6))
	# La puerta de abajo, que da hacia dentro.
	var door := placement * Vector3(outer.x * 0.5, WallDesign.CELL, outer.z - 1.0)
	_line(door, door + placement.basis.y * 2.0, Color(gate_color, 0.95))


func _quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, color: Color) -> void:
	for v: Vector3 in [p0, p1, p2, p0, p2, p3]:
		_mesh.surface_set_color(color)
		_mesh.surface_add_vertex(v)


func _line(a: Vector3, b: Vector3, color: Color) -> void:
	_mesh.surface_set_color(color)
	_mesh.surface_add_vertex(a)
	_mesh.surface_set_color(color)
	_mesh.surface_add_vertex(b)


# --- Panel ----------------------------------------------------------------------------------------

func _show_hud() -> void:
	if _hud == null:
		_build_hud()
	var ui_scale := GameTheme.scale_for(get_viewport())
	_hud_root.theme = GameTheme.build(ui_scale)
	_hud_hint.custom_minimum_size.x = 720.0 * ui_scale
	_hud_title.text = "WALL_EDIT_TITLE" if _editing != null else "WALL_SITE_NAME"
	_hud_hint.text = "WALL_EDIT_HINT" if _editing != null else "WALL_PLACE_HINT"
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
	_hud_title.text = "WALL_SITE_NAME"
	_hud_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_hud_title)
	_hud_stats = Label.new()
	_hud_stats.theme_type_variation = &"StatLabel"
	_hud_stats.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_hud_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_hud_stats)
	_hud_cost = Label.new()
	_hud_cost.theme_type_variation = &"StatLabel"
	_hud_cost.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_hud_cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_hud_cost)
	_hud_state = Label.new()
	_hud_state.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_hud_state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_hud_state)
	_hud_hint = Label.new()
	_hud_hint.theme_type_variation = &"HintLabel"
	_hud_hint.text = "WALL_PLACE_HINT"
	_hud_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hud_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_hud_hint)


func _refresh_hud() -> void:
	if _hud == null or not _hud.visible:
		return
	var towers := 0
	for tower: Dictionary in _layout.get("towers", []):
		if not tower.is_empty():
			towers += 1
	var sides: Array = _layout.get("sides", [])
	var posterns := 0
	for s: int in _posterns:
		posterns += (_posterns[s] as Array).size()
	_hud_stats.text = tr("WALL_PLACE_STATS") % [ItemTrait.number(snappedf(float(_layout.get("length", 0.0)), 1.0)),
		sides.size(), towers, _gates.size(), posterns, WallDesign.height(_design)]
	_hud_cost.text = tr("WALL_PLACE_COST") % [int(_layout.get("hits", 0)), int(_layout.get("stones", 0))]
	var problem := int(_layout.get("problem", WallDesign.Problem.NONE))
	if _editing != null:
		var changes := _edit_changes()
		_hud_cost.text = tr("WALL_EDIT_SUMMARY") % Array(changes)
	if problem != WallDesign.Problem.NONE:
		_hud_state.text = problem_text(problem, _layout)
	elif _editing != null:
		_hud_state.text = tr("WALL_EDIT_READY")
	elif _aim_far and _closing.is_empty():
		_hud_state.text = tr("ROAD_PLACE_FAR")
	elif _layout_points.size() < 2:
		_hud_state.text = tr("WALL_PLACE_START")
	elif not _closing.is_empty():
		_hud_state.text = tr("WALL_PLACE_READY_CLOSED")
	else:
		_hud_state.text = tr("WALL_PLACE_READY")
	var bad := problem != WallDesign.Problem.NONE or (_aim_far and _closing.is_empty())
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
