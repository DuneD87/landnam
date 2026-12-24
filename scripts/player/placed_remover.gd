class_name PlacedRemover
extends Node

## Quitar con el martillo lo plantado en el suelo (GroundPlaceableTrait: bebederos, tronos, lechos,
## cofres, barriles de comida, pesebres, hogueras, hornos, estaciones de trabajo, bancadas). Con el martillo
## en modo quitar, lo apuntado se tiñe de rojo y un letrero encima dice qué es y que el clic lo quita;
## el primer clic lo arma (rojo más vivo, «clic otra vez») y el segundo, antes de DISMANTLE_WINDOW s,
## lo quita y devuelve su objeto al inventario (lo que no cabe cae al suelo), como las obras
## (SiteBuilder). Lo que no se puede quitar se dice en el letrero, sin teñirlo: lo que guarda cosas
## (cofres, barriles de comida, hogueras, hornos) tiene que estar vacío y apagado, el hogar de una casa es
## parte de ella y una bancada con alguien sentado espera a que se levante.
## Se apunta como lo que usa la E (UseTarget): el rayo de la cámara contra la caja de cada cosa,
## porque muchas no tienen colisión; gana a un bloque si está delante de él.

const Furniture := preload("res://scripts/world/furniture.gd")
## Tiempo para el segundo clic que quita (s).
const DISMANTLE_WINDOW := 4.0
const TINT := Color(0.9, 0.1, 0.06, 0.32)
const TINT_ARMED := Color(1.0, 0.04, 0.02, 0.58)
## Cuánto late el tinte (alfa) y a qué ritmo (Hz).
const PULSE := 0.1
const PULSE_HZ := 1.6
const LABEL_RED := Color(1.0, 0.42, 0.36)
const LABEL_BLOCKED := Color(0.95, 0.75, 0.35)
## Lo que sube el letrero por encima de la caja (m).
const LABEL_LIFT := 0.3

## Lo apuntado (null si nada).
var target: Node3D = null

var _player: PlayerController
var _armed: Node3D = null
var _armed_left := 0.0
var _problem := ""
var _overlay: StandardMaterial3D
## Las mallas teñidas de [target] y el material_overlay que tenían.
var _tinted := {}
var _label: Label3D
var _time := 0.0


func setup(player: PlayerController) -> void:
	_player = player
	name = "PlacedRemover"
	_overlay = StandardMaterial3D.new()
	_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_overlay.albedo_color = TINT
	_overlay.render_priority = 5
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = true
	_label.pixel_size = 0.0005
	_label.font_size = 30
	_label.outline_size = 10
	_label.outline_modulate = Color(0.06, 0.03, 0.02, 0.9)
	_label.render_priority = 11
	_label.outline_render_priority = 10
	_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_label.visible = false
	add_child(_label)


## Busca lo plantado que apunta el rayo de la cámara ([origin], [direction]); [hit] es lo que golpea la
## física (vacío si nada). A tiro: el punto a menos de [reach] de [from]. Sin [active] no apunta nada.
func update_aim(origin: Vector3, direction: Vector3, hit: Dictionary, from: Vector3, reach: float,
		active: bool) -> void:
	var best: Node3D = null
	if active and _can_aim():
		best = _aimed(origin, direction, hit, from, reach)
	if best != target:
		_untint()
		target = best
		if target != _armed:
			_armed = null
		if target != null:
			_tint(target)
	if target == null:
		_label.visible = false
		return
	_problem = _blocker(target)
	_refresh()


func is_aiming() -> bool:
	return target != null and is_instance_valid(target) and not target.is_queued_for_deletion()


## El clic del martillo en modo quitar: el primero arma, el segundo quita. false si no se apunta a nada.
func primary_pressed() -> bool:
	if not is_aiming():
		return false
	_problem = _blocker(target)
	if _problem != "":
		_notify(_problem)
		return true
	if _armed != target or _armed_left <= 0.0:
		_armed = target
		_armed_left = DISMANTLE_WINDOW
		_refresh()
		return true
	_remove(target)
	return true


func _process(delta: float) -> void:
	_armed_left -= delta
	_time += delta
	if not is_aiming():
		return
	var armed := _armed == target and _armed_left > 0.0
	var color := TINT_ARMED if armed else TINT
	color.a += PULSE * sin(_time * TAU * PULSE_HZ)
	_overlay.albedo_color = color
	if _armed == target and _armed_left <= 0.0:
		_armed = null
		_refresh()


func _exit_tree() -> void:
	_untint()


func _can_aim() -> bool:
	var p := _player
	return p.visible and p.input_enabled and not p.free_flight_enabled and p.is_mouse_captured() \
		and not p.inventory_ui.visible and not p.combat.is_dead() and p.equipment.holds_hammer() \
		and p.building_system.build_mode \
		and p.building_system.current_action_mode == BuildingSystem.ActionMode.DESTROY


func _aimed(origin: Vector3, dir: Vector3, hit: Dictionary, from: Vector3, reach: float) -> Node3D:
	var wall: Node = null
	var wall_t := INF
	if not hit.is_empty():
		wall = hit.get("collider") as Node
		wall_t = (hit["position"] - origin).dot(dir)
		# En un barco muchas piezas comparten cuerpo: la forma golpeada dice de quién es.
		if wall is CollisionObject3D and hit.has("shape"):
			var body := wall as CollisionObject3D
			var shape_node := body.shape_owner_get_owner(body.shape_find_owner(int(hit["shape"]))) as Node
			if shape_node != null:
				wall = shape_node
	var best: Node3D = null
	var best_t := INF
	for node in get_tree().get_nodes_in_group(GroundPlaceableTrait.PLACED_GROUP):
		var placed := node as Node3D
		if placed == null or not placed.is_inside_tree() or placed.is_queued_for_deletion() \
				or placed.global_position.distance_to(from) > reach + 4.0:
			continue
		var box := UseTarget._local_box(placed)
		var xf := placed.global_transform
		var t := UseTarget._ray_box(xf.affine_inverse() * origin, xf.basis.inverse() * dir, box)
		if t < 0.0 or t >= best_t or from.distance_to(origin + dir * t) > reach:
			continue
		if UseTarget._blocked(t, wall_t, wall, placed):
			continue
		best = placed
		best_t = t
	return best


## Por qué no se puede quitar [node] ahora (texto para el letrero), o "" si se puede.
func _blocker(node: Node3D) -> String:
	if node is Campfire:
		var fire := node as Campfire
		if fire.hearth:
			return tr("REMOVE_PLACED_HEARTH")
		if fire.lit or not fire.is_empty():
			return tr("REMOVE_PLACED_PUT_OUT")
	elif node is Furnace:
		var furnace := node as Furnace
		if furnace.lit or not furnace.is_empty():
			return tr("REMOVE_PLACED_PUT_OUT")
	elif node is Storage:
		var inv := (node as Storage).inventory
		if inv.get_free_slots() != inv.max_slots:
			return tr("REMOVE_PLACED_EMPTY_FIRST")
	elif node is RowingBench:
		if is_instance_valid((node as RowingBench).occupant):
			return tr("REMOVE_PLACED_OCCUPIED")
	elif node is Furniture:
		if (node as Furniture).occupied():
			return tr("REMOVE_PLACED_OCCUPIED")
	return ""


## El objeto que se plantó para dejar [node]: su item_id o, si no lo lleva, la constante ITEM_ID de
## su script.
static func item_of(node: Node) -> ItemData:
	var id = node.get("item_id")
	if not (id is StringName or id is String) or String(id) == "":
		var script := node.get_script() as Script
		id = script.get_script_constant_map().get("ITEM_ID", &"") if script != null else &""
	return ItemCatalog.get_item(StringName(id)) if String(id) != "" else null


func _remove(node: Node3D) -> void:
	var data := item_of(node)
	_untint()
	target = null
	_armed = null
	_label.visible = false
	# Fuera de los grupos ya: se libera al acabar el cuadro y antes se volvería a contar (o guardar).
	var script := node.get_script() as Script
	var group = script.get_script_constant_map().get("GROUP") if script != null else null
	if group != null:
		node.remove_from_group(group)
	node.remove_from_group(GroundPlaceableTrait.PLACED_GROUP)
	node.remove_from_group(GameManager.SAVEABLE_GROUP)
	node.queue_free()
	AudioManager.play_material_flat(&"block_remove", &"wood")
	if data == null or BuildingSystem.free_build:
		return
	var left := _player.inventory.add_item(data, 1)
	if left > 0:
		DroppedItem.spawn(_player, data, left, _player.gravity_direction)
	_notify(tr("REMOVE_PLACED_DONE") % data.get_display_name())


func _refresh() -> void:
	if not is_aiming():
		_label.visible = false
		return
	var data := item_of(target)
	var title := data.get_display_name() if data != null else ""
	var line := ""
	if _problem != "":
		line = _problem
		_label.modulate = LABEL_BLOCKED
	else:
		var armed := _armed == target and _armed_left > 0.0
		line = tr("REMOVE_PLACED_CONFIRM" if armed else "REMOVE_PLACED_CLICK")
		_label.modulate = LABEL_RED
	_label.text = title + "\n" + line if title != "" else line
	# Lo que no se puede quitar no se tiñe: el rojo es que se va a borrar.
	for mesh: GeometryInstance3D in _tinted.keys():
		if is_instance_valid(mesh):
			mesh.material_overlay = _overlay if _problem == "" else _tinted[mesh]
	var box := UseTarget._local_box(target)
	var xf := target.global_transform
	var top := xf * (box.get_center() + Vector3(0.0, box.size.y * 0.5, 0.0))
	_label.global_position = top - _player.gravity_direction.normalized() * LABEL_LIFT
	_label.visible = true


func _tint(node: Node3D) -> void:
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D or n is MultiMeshInstance3D:
			var mesh := n as GeometryInstance3D
			_tinted[mesh] = mesh.material_overlay
			mesh.material_overlay = _overlay
		for child in n.get_children():
			stack.append(child)


func _untint() -> void:
	for mesh: GeometryInstance3D in _tinted.keys():
		if is_instance_valid(mesh):
			mesh.material_overlay = _tinted[mesh]
	_tinted.clear()


func _notify(text: String) -> void:
	if _player.hotbar != null and text != "":
		_player.hotbar.notify(text)
