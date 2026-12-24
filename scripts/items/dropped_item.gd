class_name DroppedItem
extends Node3D

## Algo soltado en el suelo (arrastrado fuera del inventario): cae delante de quien lo suelta y se
## recoge con la tecla de acción. Las armas y escudos de combate se ven con su malla, tumbados
## sobre su cara más ancha; lo demás, en un saquito. Como la lanza clavada, no es un cuerpo
## físico: cae a mano a lo largo de la gravedad hasta el suelo que encuentra un rayo, y sigue al
## origen flotante (o al barco sobre el que cae).

const GROUP := &"dropped_item"
const VisualState = preload("res://scripts/items/dropped_visual_state.gd")
## Distancia a la que se recoge (m, desde los pies de quien recoge).
const PICKUP_RANGE := 2.6
## Mirándolo (ángulo entre la vista y el objeto, grados) se recoge antes que otras cosas cercanas.
const LOOK_ANGLE := 30.0
## Desde dónde cae: altura de la mano sobre los pies y cuánto por delante del cuerpo (m).
const DROP_HEIGHT := 1.1
const DROP_AHEAD := 0.7
## Hasta dónde busca suelo por debajo de la mano (m): por un barranco abajo, también.
const GROUND_SEARCH := 60.0
const GRAVITY := 9.8
## Escenas con la malla en metros, que se pueden dejar tal cual en el suelo: armas, herramientas
## de piedra y objetos de supervivencia (carne, piel, odre).
const MESH_SCENES := ["res://scenes/items/weapons/", "res://scenes/items/survival/"]

static var _leather: StandardMaterial3D

var item_data: ItemData
var quantity: int = 1

var _down: Vector3 = Vector3.DOWN
## Malla propia que sustituye a la del item (los leños de un árbol talado, las piedras de una roca).
var _visual: Node3D = null
var _fall_left: float = 0.0
var _fall_speed: float = 0.0


## Suelta [amount] de [data] delante de [dropper] (mira por +Z), con la gravedad [down].
static func spawn(dropper: Node3D, data: ItemData, amount: int, down: Vector3) -> DroppedItem:
	var item := DroppedItem.new()
	item.item_data = data
	item.quantity = amount
	item.name = "Dropped_%s" % data.id
	dropper.get_tree().current_scene.add_child(item)
	var up := -down.normalized()
	var forward := dropper.global_basis.z - up * dropper.global_basis.z.dot(up)
	forward = forward.normalized() if forward.length_squared() > 1e-6 else up.cross(Vector3.RIGHT).normalized()
	var exclude: Array[RID] = []
	if dropper is CollisionObject3D:
		exclude.append((dropper as CollisionObject3D).get_rid())
	item._drop(dropper.global_position + up * DROP_HEIGHT, forward, up, exclude)
	return item


## Suelta [amount] de [data] desde [from] (mundo), que cae con la gravedad [down] hasta el suelo de
## debajo, girado al azar. [visual]: su malla en vez de la del item, con lo de abajo en el origen.
## [exclude]: lo que no cuenta como suelo (lo que se deshace al soltarlo).
static func spawn_at(context: Node, data: ItemData, amount: int, from: Vector3, down: Vector3,
		visual: Node3D = null, exclude: Array[RID] = []) -> DroppedItem:
	var item := DroppedItem.new()
	item.item_data = data
	item.quantity = amount
	item.name = "Dropped_%s" % data.id
	item._visual = visual
	context.get_tree().current_scene.add_child(item)
	var up := -down.normalized()
	var across := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD).normalized()
	item._drop(from, across.rotated(up, randf() * TAU), up, exclude, 0.0)
	return item


## Lo cosechado (al picar, al partir un leño) entra solo en el inventario de [receiver], si lo
## tiene, con un «+N Nombre» en [at] que sube hacia [up]; si no cabe todo, avisa ahí mismo.
## Devuelve lo que no ha cabido, para soltarlo.
static func give(receiver: Node, data: ItemData, amount: int, at: Vector3, up: Vector3) -> int:
	if not is_instance_valid(receiver) or data == null or amount <= 0:
		return amount
	var inventory := receiver.get("inventory") as Inventory
	if inventory == null:
		return amount
	var left := inventory.add_item(data, amount)
	# Lo que saca un colono (Companion) entra en su morral sin sonido ni aviso.
	if receiver is Companion:
		return left
	if left < amount:
		AudioManager.play_ui(&"item_pickup")
		PickupPopup.spawn(receiver, at, up, "+%d %s" % [amount - left, data.get_display_name()])
	if left > 0:
		PickupPopup.spawn(receiver, at - up * 0.25, up, receiver.tr(&"HARVEST_NO_ROOM"), PickupPopup.WARNING)
	return left


## Lo soltado al alcance de [picker] que se recoge con la tecla de acción. Con [look_dir] (la
## vista desde [look_from]), solo lo que se está mirando; sin ella, lo más cercano.
static func find(picker: Node3D, look_from: Vector3 = Vector3.ZERO, look_dir: Vector3 = Vector3.ZERO) -> DroppedItem:
	var best: DroppedItem = null
	var best_score := INF
	for node in picker.get_tree().get_nodes_in_group(GROUP):
		var item := node as DroppedItem
		if item == null or item.item_data == null or item.quantity <= 0:
			continue
		var d := item.global_position.distance_to(picker.global_position)
		if d > PICKUP_RANGE:
			continue
		var score := d
		if look_dir != Vector3.ZERO:
			var angle := rad_to_deg(look_dir.angle_to(item.global_position - look_from))
			if angle > LOOK_ANGLE:
				continue
			score = angle
		if score < best_score:
			best = item
			best_score = score
	return best


## Lo mete en [inventory]; lo que no cabe se queda en el suelo. Devuelve true si ha entrado algo.
func pick_into(inventory: Inventory) -> bool:
	if quantity <= 0 or is_queued_for_deletion():
		return false
	# add_item emite señales síncronas: el montón ya no debe ofrecerse mientras se inserta.
	var amount := quantity
	quantity = 0
	var left := inventory.add_item(item_data, amount)
	quantity = left
	if left >= amount:
		return false
	AudioManager.play_ui(&"item_pickup")
	if quantity <= 0:
		queue_free()
	return true


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group(UseTarget.GROUP)
	add_to_group("floating_origin")


func use(player: PlayerController) -> bool:
	return pick_into(player.inventory)


func can_use() -> bool:
	return item_data != null and quantity > 0


## Se mide cada vez: su malla puede cambiar de sitio.
func use_box() -> AABB:
	return UseTarget.measure(self)


## El suelo participa en la misma instantánea que mochilas y contenedores. Las lanzas clavadas
## también son un objeto del mundo: al cargar se reconstruyen con su malla como DroppedItem.
static func capture_all(tree: SceneTree) -> Dictionary:
	var saved := {}
	for node in tree.get_nodes_in_group(GROUP):
		var item := node as DroppedItem
		if item != null and item.item_data != null and not item.is_queued_for_deletion() and item.quantity > 0:
			var entry := _capture(item, item.item_data, item.quantity, item._visual)
			entry["down"] = VisualState.encode(item._down)
			entry["fall_left"] = item._fall_left
			entry["fall_speed"] = item._fall_speed
			saved[str(item.get_instance_id())] = entry
	for node in tree.get_nodes_in_group(CombatProjectile.PICKUP_GROUP):
		var projectile := node as CombatProjectile
		if projectile != null and projectile.is_pickable() and projectile.item_data != null:
			saved[str(projectile.get_instance_id())] = _capture(projectile, projectile.item_data, 1, projectile._visual)
	return saved


static func _capture(node: Node3D, data: ItemData, amount: int, visual: Node3D) -> Dictionary:
	var fo := node.get_tree().get_first_node_in_group("floating_origin_manager") as FloatingOrigin
	var xform := node.global_transform
	if fo != null:
		xform.origin = fo.to_canonical(xform.origin)
	var holder := node.get_parent() as DynamicGridBody
	return {"item_id": String(data.id), "quantity": amount, "transform": VisualState.encode(xform),
		"grid_id": String(holder.get_meta("grid_id", "")) if holder != null else "",
		"local_transform": VisualState.encode(node.transform), "visual": VisualState.capture(visual)}


static func clear_all(tree: SceneTree) -> void:
	for node in tree.get_nodes_in_group(GROUP):
		node.free()


## Después de restaurar las grids, porque los barcos se recrean al cargar.
static func restore_all(tree: SceneTree, saved: Dictionary) -> void:
	var fo := tree.get_first_node_in_group("floating_origin_manager") as FloatingOrigin
	for entry: Dictionary in saved.values():
		var data := ItemCatalog.get_item(StringName(entry.get("item_id", "")))
		var xform: Variant = VisualState.decode(entry.get("transform", ""))
		var amount := int(entry.get("quantity", 0))
		if data == null or amount <= 0 or not xform is Transform3D:
			continue
		var item := DroppedItem.new()
		item.item_data = data
		item.quantity = amount
		item.name = "Dropped_%s" % data.id
		var grid := GridManager.get_grid(entry.get("grid_id", "")) as DynamicPlanetGrid
		var holder := grid._body if grid != null else null
		var attached := is_instance_valid(holder) and holder.is_inside_tree() and not holder.is_queued_for_deletion()
		var parent: Node = holder if attached else tree.current_scene
		parent.add_child(item)
		if attached:
			item.remove_from_group("floating_origin")
			item.transform = VisualState.decode(entry.local_transform)
		else:
			if fo != null:
				xform.origin = fo.from_canonical(xform.origin)
			item.global_transform = xform
		var meshes: Array = entry.get("visual", [])
		if not meshes.is_empty():
			item._visual = VisualState.restore(meshes)
		item.add_child(item._make_visual())
		var down: Variant = VisualState.decode(entry.get("down", VisualState.encode(Vector3.DOWN)))
		item._down = down if down is Vector3 else Vector3.DOWN
		item._fall_left = float(entry.get("fall_left", 0.0))
		item._fall_speed = float(entry.get("fall_speed", 0.0))
		item.set_physics_process(item._fall_left > 0.0)
		item.reset_physics_interpolation()


## Lo suelta desde la mano [hand] (a la altura de la mano sobre los pies), [ahead] por delante
## si no hay pared, y lo deja cayendo hasta el suelo de debajo.
func _drop(hand: Vector3, forward: Vector3, up: Vector3, exclude: Array[RID], ahead: float = DROP_AHEAD) -> void:
	var space := get_world_3d().direct_space_state
	var from := hand + forward * ahead
	if ahead > 0.0:
		var wall := space.intersect_ray(PhysicsRayQueryParameters3D.create(hand, from, PhysicsLayers.WORLD, exclude))
		if not wall.is_empty():
			from = (wall.position as Vector3) - forward * 0.15
	var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from - up * GROUND_SEARCH,
		PhysicsLayers.WORLD, exclude))
	# Tumbado sobre el suelo que encuentra (en cuesta, a lo largo de ella), girado al azar.
	var ground_up := up
	if not ground.is_empty() and (ground.normal as Vector3).dot(up) > 0.5:
		ground_up = ground.normal
	var basis := Basis.looking_at(forward - ground_up * forward.dot(ground_up), ground_up)
	global_transform = Transform3D(Basis(ground_up, randf() * TAU) * basis, from)
	add_child(_make_visual())
	_down = -up
	_fall_left = GROUND_SEARCH if ground.is_empty() else (from - (ground.position as Vector3)).dot(up)
	# Sobre un barco, colgado de él y ya en su sitio (cayendo, el barco se movería debajo).
	var holder := ground.get("collider") as Node3D
	if holder is DynamicGridBody:
		global_position = ground.position
		_fall_left = 0.0
		remove_from_group("floating_origin")
		var xform := global_transform
		get_parent().remove_child(self)
		holder.add_child(self)
		global_transform = xform
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	if _fall_left <= 0.0:
		set_physics_process(false)
		return
	_fall_speed += GRAVITY * delta
	var step := minf(_fall_speed * delta, _fall_left)
	global_position += _down * step
	_fall_left -= step


## La malla del arma o escudo (en metros), tumbada sobre su cara más ancha con lo de abajo en el
## origen; si no la hay, un saquito.
func _make_visual() -> Node3D:
	if _visual != null:
		return _visual
	var path := item_data.scene_path
	if not MESH_SCENES.any(func(prefix: String) -> bool: return path.begins_with(prefix)) \
			or not ResourceLoader.exists(path):
		return _sack()
	var visual: Node3D = (load(path) as PackedScene).instantiate()
	var box := _local_aabb(visual)
	if box.size == Vector3.ZERO:
		return visual
	# Su eje más fino, hacia arriba.
	var axes := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	var thin: Vector3 = axes[0]
	for axis: Vector3 in axes:
		if box.size.dot(axis) < box.size.dot(thin):
			thin = axis
	var rot := Basis(Quaternion(thin, Vector3.UP))
	var turned := Transform3D(rot, Vector3.ZERO) * box
	var center := turned.get_center()
	visual.transform = Transform3D(rot, -Vector3(center.x, turned.position.y, center.z))
	return visual


## Caja de las mallas de [root] en su propio marco (sin estar aún en el árbol).
static func _local_aabb(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var xform := Transform3D.IDENTITY
		var node: Node = mi
		while node != root and node is Node3D:
			xform = (node as Node3D).transform * xform
			node = node.get_parent()
		var local := xform * mi.get_aabb()
		box = local if first else box.merge(local)
		first = false
	return box


## Saquito de cuero atado: lo que no tiene malla propia (materiales, ropa, herramientas).
static func _sack() -> Node3D:
	if _leather == null:
		_leather = StandardMaterial3D.new()
		_leather.albedo_color = Color(0.36, 0.25, 0.15)
		_leather.roughness = 0.9
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.15
	sphere.height = 0.2
	sphere.material = _leather
	body.mesh = sphere
	body.position = Vector3(0.0, 0.1, 0.0)
	root.add_child(body)
	var neck := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.035
	cone.bottom_radius = 0.06
	cone.height = 0.08
	cone.material = _leather
	neck.mesh = cone
	neck.position = Vector3(0.0, 0.22, 0.0)
	root.add_child(neck)
	return root
