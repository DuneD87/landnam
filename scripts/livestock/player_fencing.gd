class_name PlayerFencing
extends Node

## La cerca con el martillo (B → Cercas, BuildingSystem.fence_kind). Poniendo postes (&"fence"):
## - el clic sobre el suelo planta un poste: el primero empieza una cerca y los siguientes, a entre
##   FenceMesh.MIN_SPAN y MAX_SPAN m del último, la siguen con sus varas;
## - el clic sobre el primer poste cierra el cercado;
## - el clic sobre la punta de una cerca abierta la sigue desde ahí.
## Con el portillo (&"fence_gate"), el clic sobre un tramo de varas lo cambia por un portillo. Quitando
## (H), el clic sobre un poste o un tramo lo quita y devuelve lo que costó. Un fantasma enseña dónde irá,
## verde si se puede y rojo si no; el clic que no se puede dice por qué. Ver docs/livestock.md.

const GOOD := Color(0.55, 0.9, 0.4, 0.45)
const BAD := Color(0.95, 0.35, 0.3, 0.45)
## A menos de esto (m) de un poste, el clic es sobre él.
const SNAP := 0.6
## A menos de esto (m) de un tramo, el clic es sobre él.
const SEGMENT_REACH := 0.6
## Lo más empinado donde se planta un poste (grados).
const MAX_SLOPE := 40.0
## Lo que sube o baja como mucho un tramo (m).
const MAX_RISE := 1.2
## La cerca que se va poniendo se olvida si el jugador se aleja más de esto de su punta (m).
const CHAIN_FORGET := 25.0

var _player: PlayerController
## La cerca que se va poniendo y por qué punta (la última; si no, la primera).
var _chain: Fence
var _chain_at_end := true
## Lo que haría el clic: {"action", "ok", "reason", ...}.
var _target := {}
var _ghost: MeshInstance3D
var _ghost_leaf: MeshInstance3D
var _ghost_key := ""
var _good_material: StandardMaterial3D
var _bad_material: StandardMaterial3D


func setup(player: PlayerController) -> void:
	_player = player
	name = "Fencing"
	_good_material = _ghost_material(GOOD)
	_bad_material = _ghost_material(BAD)
	_ghost = MeshInstance3D.new()
	_ghost.top_level = true
	_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.visible = false
	add_child(_ghost)
	_ghost_leaf = MeshInstance3D.new()
	_ghost_leaf.top_level = true
	_ghost_leaf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost_leaf.visible = false
	add_child(_ghost_leaf)


static func _ghost_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	return mat


## Si el martillo pone cercas ahora.
func active() -> bool:
	return _player != null and _player.building_system.build_mode and _player.building_system.is_fence_mode()


func _process(_delta: float) -> void:
	if not active():
		_hide()
		if _player != null and not _player.building_system.is_fence_mode():
			_chain = null
		return
	if _chain != null and (not is_instance_valid(_chain) or _chain.is_queued_for_deletion() or _chain.closed \
			or _chain.posts.is_empty() \
			or _chain.post_world(_end_index()).distance_to(_player.global_position) > CHAIN_FORGET):
		_chain = null


func _end_index() -> int:
	return _chain.posts.size() - 1 if _chain_at_end else 0


# --- Apuntar --------------------------------------------------------------------------------------

## Lo que mira el martillo ([ray_hit], el rayo de la cámara; vacío si nada).
func aim(ray_hit: Dictionary) -> void:
	if not active():
		_hide()
		return
	_target = _find_target(ray_hit)
	_draw()


func _find_target(ray_hit: Dictionary) -> Dictionary:
	if ray_hit.is_empty():
		return {}
	var point: Vector3 = ray_hit.position
	var up := _up_at(point)
	var destroy := _player.building_system.current_action_mode == BuildingSystem.ActionMode.DESTROY
	var part := _part_near(point)
	if destroy:
		if part.is_empty():
			return {}
		return {"action": &"remove", "ok": true, "fence": part.fence, "kind": part.kind, "index": part.index}
	if _player.building_system.fence_kind == &"fence_gate":
		if part.is_empty() or part.kind != &"segment":
			return {"action": &"gate", "ok": false, "reason": "FENCE_AIM_SEGMENT", "point": point, "up": up}
		var fence: Fence = part.fence
		var ok: bool = not fence.gates.has(part.index)
		return {"action": &"gate", "ok": ok, "reason": "FENCE_ALREADY_GATE", "fence": fence, "index": part.index}
	# Postes.
	if not part.is_empty() and part.kind == &"post":
		var fence: Fence = part.fence
		var i: int = part.index
		if _chain != null and fence == _chain:
			var other := 0 if _chain_at_end else _chain.posts.size() - 1
			if i == other and _chain.posts.size() >= 3:
				var span := _chain.post_world(_end_index()).distance_to(_chain.post_world(other))
				return {"action": &"close", "ok": span <= FenceMesh.MAX_SPAN + 0.05, "reason": "FENCE_TOO_FAR",
					"fence": fence, "index": i}
			if i == _end_index():
				return {"action": &"none", "ok": false, "reason": "FENCE_CHAIN_HERE", "fence": fence, "index": i}
		if fence.is_end(i) and fence != _chain:
			return {"action": &"pick", "ok": true, "fence": fence, "index": i}
		return {"action": &"post", "ok": false, "reason": "FENCE_POST_THERE", "fence": fence, "index": i}
	var on_ground := _is_ground(ray_hit.get("collider"))
	var normal: Vector3 = ray_hit.get("normal", up)
	var steep := normal.dot(up) < cos(deg_to_rad(MAX_SLOPE))
	var target := {"action": &"start", "ok": true, "point": point, "up": up}
	if _chain != null:
		var from := _chain.post_world(_end_index())
		target.action = &"extend"
		target.from = from
		target.from_up = (_chain.global_transform.basis * _chain.up_at(_end_index())).normalized()
		var flat := (point - from).slide(up)
		var rise := absf((point - from).dot(up))
		if flat.length() > FenceMesh.MAX_SPAN:
			return _bad(target, "FENCE_TOO_FAR")
		if flat.length() < FenceMesh.MIN_SPAN:
			return _bad(target, "FENCE_TOO_CLOSE")
		if rise > MAX_RISE:
			return _bad(target, "FENCE_TOO_STEEP")
		if _chain.posts.size() >= Fence.MAX_POSTS:
			return _bad(target, "FENCE_TOO_LONG")
	if not on_ground:
		return _bad(target, "FENCE_NEED_GROUND")
	if steep:
		return _bad(target, "FENCE_TOO_STEEP")
	if _post_within(point, FenceMesh.MIN_SPAN * 0.8):
		return _bad(target, "FENCE_TOO_CLOSE")
	return target


static func _bad(target: Dictionary, reason: String) -> Dictionary:
	target.ok = false
	target.reason = reason
	return target


## Lo de una cerca más cerca de [point]: {"fence", "kind", "index"}, o vacío.
func _part_near(point: Vector3) -> Dictionary:
	var best := {}
	var best_d := INF
	for node in get_tree().get_nodes_in_group(Fence.GROUP):
		var fence := node as Fence
		if fence == null or not fence.is_inside_tree() or fence.is_queued_for_deletion():
			continue
		var part := fence.part_at(point, SEGMENT_REACH, SNAP)
		if part.is_empty():
			continue
		# Un poste gana a un tramo de otra cerca.
		var d := float(part.distance) - (1.0 if part.kind == &"post" else 0.0)
		if d < best_d:
			best_d = d
			best = {"fence": fence, "kind": part.kind, "index": part.index}
	return best


func _post_within(point: Vector3, reach: float) -> bool:
	for node in get_tree().get_nodes_in_group(Fence.GROUP):
		var fence := node as Fence
		if fence == null or not fence.is_inside_tree():
			continue
		for i in fence.posts.size():
			if fence.post_world(i).distance_to(point) < reach:
				return true
	return false


func _is_ground(collider: Variant) -> bool:
	return collider is VoxelLodTerrain or collider is VoxelTerrain


func _up_at(point: Vector3) -> Vector3:
	var terrain := _player.planet.get("voxel_terrain") as Node3D if _player.planet != null else null
	if terrain == null:
		return -_player.gravity_direction.normalized()
	return (point - terrain.global_position).normalized()


# --- El fantasma ----------------------------------------------------------------------------------

func _hide() -> void:
	if _ghost != null:
		_ghost.visible = false
		_ghost_leaf.visible = false
	_ghost_key = ""


func _draw() -> void:
	if _target.is_empty() or _target.action == &"none":
		_hide()
		return
	# El primer poste no cambia de forma al mover la mirada: solo se mueve. Lo demás se rehace cuando el
	# sitio cambia 5 cm.
	var point: Vector3 = _target.get("point", Vector3.ZERO)
	var moves_only: bool = _target.action == &"start"
	var key := "%s|%s|%s|%s|%s" % [_target.action, _target.ok, _target.get("index", -1),
		str(_target.get("fence", null)), "" if moves_only else str(point.snapped(Vector3.ONE * 0.05))]
	if key == _ghost_key:
		if moves_only:
			_ghost.global_transform = Transform3D(Basis.IDENTITY, point)
		return
	_ghost_key = key
	var material := _good_material if _target.ok else _bad_material
	if _target.action == &"remove":
		material = _bad_material
	_ghost_leaf.visible = false
	var builder := ProcMesh.Builder.new()
	var origin := Vector3.ZERO
	match _target.action:
		&"start", &"extend":
			origin = _target.point
			FenceMesh.post(builder, Vector3.ZERO, _target.up)
			if _target.action == &"extend":
				FenceMesh.rails(builder, (_target.from as Vector3) - origin, _target.from_up, Vector3.ZERO, _target.up)
		&"close":
			var fence: Fence = _target.fence
			var a := fence.post_world(_end_index())
			var b := fence.post_world(_target.index)
			origin = a
			var basis := fence.global_transform.basis
			FenceMesh.rails(builder, Vector3.ZERO, (basis * fence.up_at(_end_index())).normalized(), b - a,
				(basis * fence.up_at(_target.index)).normalized())
		&"pick", &"post":
			var fence: Fence = _target.fence
			origin = fence.post_world(_target.index)
			FenceMesh.post(builder, Vector3.ZERO, (fence.global_transform.basis * fence.up_at(_target.index)).normalized())
		&"remove":
			var fence: Fence = _target.fence
			var basis := fence.global_transform.basis
			if _target.kind == &"post":
				origin = fence.post_world(_target.index)
				FenceMesh.post(builder, Vector3.ZERO, (basis * fence.up_at(_target.index)).normalized())
			else:
				var ends := fence.segment_posts(_target.index)
				origin = fence.post_world(ends.x)
				FenceMesh.rails(builder, Vector3.ZERO, (basis * fence.up_at(ends.x)).normalized(),
					fence.post_world(ends.y) - origin, (basis * fence.up_at(ends.y)).normalized())
		&"gate":
			if not _target.has("fence"):
				_ghost.visible = false
				return
			var fence: Fence = _target.fence
			var ends := fence.segment_posts(_target.index)
			var a := fence.post_world(ends.x)
			var b := fence.post_world(ends.y)
			var up := (fence.global_transform.basis * fence.up_at(ends.x)).normalized()
			var x := (b - a).slide(up).normalized()
			var leaf := ProcMesh.Builder.new()
			FenceMesh.gate_leaf(leaf, FenceMesh.gate_length(a, b - (b - a).dot(up) * up))
			_ghost_leaf.mesh = FenceMesh.commit(leaf)
			_ghost_leaf.material_override = material
			_ghost_leaf.global_transform = Transform3D(Basis(x, up, x.cross(up)), a + x * FenceMesh.POST_RADIUS.x)
			_ghost_leaf.visible = true
			_ghost.visible = false
			return
	_ghost.mesh = FenceMesh.commit(builder)
	_ghost.material_override = material
	_ghost.global_transform = Transform3D(Basis.IDENTITY, origin)
	_ghost.visible = true


# --- El clic --------------------------------------------------------------------------------------

## El clic del martillo con una cerca elegida. true si era de esto (siempre, en modo cerca).
func primary() -> bool:
	if not active():
		return false
	if _target.is_empty():
		return true
	if not _target.ok:
		if _target.has("reason"):
			_notify(tr(String(_target.reason)))
		return true
	match _target.action:
		&"start":
			if not _pay(FenceMesh.POST_COST):
				return true
			_chain = Fence.create(_player.planet, _target.point, _target.up)
			_chain_at_end = true
			_placed()
			_notify(tr("FENCE_STARTED"))
		&"extend":
			if not _pay(FenceMesh.add_cost(FenceMesh.POST_COST, FenceMesh.RAIL_COST)):
				return true
			_chain.add_post(_target.point, _chain_at_end)
			_placed()
		&"close":
			if not _pay(FenceMesh.RAIL_COST):
				return true
			var fence: Fence = _target.fence
			fence.close_loop()
			_chain = null
			_placed()
			_notify(tr("FENCE_CLOSED") % roundi(fence.area()))
		&"pick":
			var fence: Fence = _target.fence
			_chain = fence
			_chain_at_end = int(_target.index) == fence.posts.size() - 1
			_notify(tr("FENCE_CONTINUE"))
		&"gate":
			if not _pay(FenceMesh.GATE_COST):
				return true
			_refund(FenceMesh.RAIL_COST)
			(_target.fence as Fence).set_gate(_target.index, true)
			_placed()
			_notify(tr("FENCE_GATE_DONE"))
		&"remove":
			var fence: Fence = _target.fence
			if fence == _chain:
				_chain = null
			var back: Dictionary = fence.remove_post(_target.index) if _target.kind == &"post" \
				else fence.remove_segment(_target.index)
			_refund(back)
			AudioManager.play_material_flat(&"block_remove", &"wood")
	_ghost_key = ""
	_target = {}
	_hide()
	return true


func _placed() -> void:
	AudioManager.play_material_flat(&"block_place", &"wood")


func _pay(cost: Dictionary) -> bool:
	if BuildingSystem.free_build:
		return true
	var missing := BuildCost.missing(cost, _player.inventory)
	if missing.is_empty():
		return BuildCost.pay(cost, _player.inventory)
	var names: PackedStringArray = []
	for id: StringName in missing:
		var data := ItemCatalog.get_item(id)
		names.append("%d %s" % [int(missing[id]), data.get_display_name().to_lower() if data != null else String(id)])
	_notify(tr("FENCE_MISSING") % ", ".join(names))
	return false


func _refund(cost: Dictionary) -> void:
	if BuildingSystem.free_build or cost.is_empty():
		return
	BuildCost.give(cost, _player.inventory, _player, _player.gravity_direction)


func _notify(text: String) -> void:
	if _player.hotbar != null:
		_player.hotbar.notify(text)
