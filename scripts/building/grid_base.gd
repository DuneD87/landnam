class_name GridBase
extends RefCounted

## Base de una grid de bloques: guarda los bloques colocados, reconstruye mesh y colisión por
## chunks (cubos macizos como cajas fusionadas; rampas/esquinas con nodo propio) y define las
## conversiones mundo↔grid. Las subclases implementan el anclaje al planeta y los nodos padre.

signal block_placed(grid_pos: Vector3i, block_id: int)
signal block_removed(grid_pos: Vector3i)
signal props_changed()

const CHUNK_SHIFT := 4

## Energía (J) que absorbe un bloque de 1 m³ antes de romperse, si su BlockData no la define.
const DEFAULT_IMPACT_TOUGHNESS := 6000.0
## Tope de alcance de un impacto, en celdas de radio: sin él una caída fuerte borraría la nave entera.
const IMPACT_MAX_RADIUS_CELLS := 50
## Tope de bloques destruidos por impacto. El radio acota la forma, esto acota el COSTE: a
## velocidad de embestida la energía da para borrar el casco entero, y reconstruir todos sus
## chunks en un frame es un parón de cientos de ms por mucho que se optimice cada fase.
const IMPACT_MAX_BLOCKS := 250

var grid_id: String = ""
var cell_size: float = 1.0
var planet_node: Node3D = null

var _blocks: Dictionary = {}
var _props: Dictionary = {}
var _chunk_meshes: Dictionary = {}
var _chunk_blocks: Dictionary = {}
var _chunk_colliders: Dictionary = {}
var _total_volume: float = 0.0
var _total_mass: float = 0.0
var mesh_materials: Dictionary = {}
var _suppress_rebuild: bool = false
var _batch_depth: int = 0
var _dirty_chunks: Dictionary = {}

## Al editar, la malla de los chunks se hace en un hilo (ChunkMeshJobs) y llega uno o dos fotogramas
## después; la colisión se rehace en el acto. A false, todo en el acto (sondas A/B).
static var async_meshing := true
## Sube cada vez que se pide o se pone la malla de un chunk: el resultado de un hilo solo se pone si
## sigue siendo el último pedido.
var _mesh_serial: Dictionary = {}
## Sube al vaciar la grid: lo que estuviera en vuelo se descarta.
var _mesh_epoch: int = 0

## Jolt rehace el compuesto ENTERO de un cuerpo cada vez que se le pone, quita o mueve una forma: llenar
## de una en una un cuerpo con N formas cuesta N² (un barco de 1.500 formas, 330 ms al cargarlo; quitarle
## 250 bloques de un impacto, 63 ms). Fuera del espacio de física no rehace nada y al volver lo monta una
## vez (13 y 7 ms). Mientras dura una edición, el cuerpo de las formas de la grid sale del espacio
## (hold_shapes). A false, como antes (A/B, consola: gridshapes).
static var batch_shapes := true
## Cuerpos fuera del espacio por una edición: id de instancia → {count, space}. Varias grids comparten
## cuerpo (las de un barco): sale con la primera y vuelve con la última.
static var _shape_holds: Dictionary = {}
## Ediciones abiertas en esta grid y el cuerpo que retiene.
var _shape_edit_depth := 0
var _held_body: CollisionObject3D = null
var _bulk_shape_edit := false

## Sube en cada alta o baja de bloque. Los análisis que corren en worker guardan el valor al
## lanzarse y lo comparan al aplicar: si cambió, el resultado es viejo. Comparar unos enteros en
## lugar de revisar celda a celda, que a 18.000 bloques se come el frame del corte.
## Dañar un bloque NO lo sube: la vida no cambia la conectividad, que es lo que se analiza.
var edit_version: int = 0

## El blueprint del que salió: {"name", "index": cuál de sus grids es, "offset": lo que hay que sumar
## (m, [x, y, z]) a una posición del blueprint para llevarla a su espacio de grid}, o {} si se hizo a
## mano. Lo apuntan colocarlo, guardarla como blueprint y acabar de repararla; pasa a la grid dinámica
## en que se convierte y a los trozos en que se parte. Con él RepairSite no tiene que buscarlo.
var source_blueprint: Dictionary = {}

## Mientras nadie la toque, la casa de un poblado de la que es ("<poblado>:<casa>", SettlementManager):
## no se guarda con la partida, porque se vuelve a levantar de su prefab. "" en todo lo demás.
var settlement: String = ""

## Transform mundo de la grid (subclases deben implementarlo).
func get_grid_world_transform() -> Transform3D:
	push_warning("[GridBase] get_grid_world_transform() no implementado")
	return Transform3D.IDENTITY

## Transform local de la MeshInstance3D (subclases deben implementarlo).
func _get_mesh_local_transform() -> Transform3D:
	push_warning("[GridBase] _get_mesh_local_transform() no implementado")
	return Transform3D.IDENTITY

## Nodo padre de la MeshInstance3D (subclases deben implementarlo).
func _get_mesh_parent() -> Node3D:
	push_warning("[GridBase] _get_mesh_parent() no implementado")
	return null

## Crea y añade a la escena el nodo de colisión de un bloque no-cubo (subclases deben implementarlo).
func _create_block_node(grid_pos: Vector3i, block_data: BlockData, rotation_basis: Basis,world_transform: Transform3D) -> Node3D:
	push_warning("[GridBase] _create_block_node() no implementado")
	return null

## Nodo de colisión padre de las cajas fusionadas de cubos (subclases deben implementarlo).
func _get_collision_parent() -> Node3D:
	push_warning("[GridBase] _get_collision_parent() no implementado")
	return null

## Ancla física de un prop, con collider y metas grid_id/prop_key; anchor_local está en espacio
## de grid centrado en el collider. Sin [_solid], en PhysicsLayers.CLIMBABLE y sin chocar con nada
## (subclases deben implementarlo).
func _create_prop_anchor(_key: String, _anchor_local: Transform3D, _collider_size: Vector3,
		_solid: bool = true) -> Node3D:
	push_warning("[GridBase] _create_prop_anchor() no implementado")
	return null

## Transform del ancla de un prop respecto a su padre, con [anchor_local] en espacio de grid.
func _prop_anchor_transform(anchor_local: Transform3D) -> Transform3D:
	return anchor_local

## El cuerpo que lleva las formas de la grid si ya existe, sin crearlo (subclases).
func _existing_shape_body() -> CollisionObject3D:
	return null


## Saca [body] del espacio de física hasta el release_shapes que lo empareje: los cambios de formas de
## mientras no rehacen su compuesto. Anidable y compartido entre grids.
static func hold_shapes(body: CollisionObject3D) -> void:
	if body == null or not is_instance_valid(body):
		return
	var id := body.get_instance_id()
	var entry: Dictionary = _shape_holds.get(id, {})
	if entry.is_empty():
		var space := PhysicsServer3D.body_get_space(body.get_rid())
		entry = {"count": 0, "space": space}
		if space.is_valid():
			PhysicsServer3D.body_set_space(body.get_rid(), RID())
		_shape_holds[id] = entry
	entry["count"] += 1


## Devuelve [body] a su espacio cuando se cierra la última retención: Jolt monta su forma una vez.
static func release_shapes(body: CollisionObject3D) -> void:
	if body == null:
		return
	var id := body.get_instance_id()
	var entry: Dictionary = _shape_holds.get(id, {})
	if entry.is_empty():
		return
	entry["count"] -= 1
	if entry["count"] > 0:
		return
	_shape_holds.erase(id)
	# Si mientras tanto salió del árbol, al volver a entrar ya se pone su espacio él solo.
	if (entry["space"] as RID).is_valid() and is_instance_valid(body) and body.is_inside_tree() \
			and not body.is_queued_for_deletion():
		PhysicsServer3D.body_set_space(body.get_rid(), body.get_world_3d().space)


## Abre una edición de las formas de la grid (anidable): el cuerpo sale del espacio hasta cerrarla.
func _begin_shape_edit() -> void:
	_shape_edit_depth += 1
	_ensure_shape_hold()


func _end_shape_edit() -> void:
	_shape_edit_depth = maxi(0, _shape_edit_depth - 1)
	if _shape_edit_depth == 0 and _held_body != null:
		release_shapes(_held_body)
		_held_body = null


## Con una edición abierta, retiene el cuerpo en cuanto exista (el de una grid estática nace con su
## primera caja).
func _ensure_shape_hold() -> void:
	if not batch_shapes or _shape_edit_depth == 0 or _held_body != null:
		return
	var body := _existing_shape_body()
	if body != null:
		_held_body = body
		hold_shapes(body)


## Quita un nodo del árbol en el acto y lo libera después. Con queue_free solo, su forma se iría al final
## del fotograma, con la edición ya cerrada y el cuerpo otra vez en el espacio.
static func _drop_node(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.queue_free()


## Hook tras colocar un bloque, para lógica específica de la subclase.
func _on_block_placed_hook(_grid_pos: Vector3i) -> void:
	pass

## Hook tras eliminar un bloque, para limpieza específica de la subclase.
func _on_block_removed_hook(_info: Dictionary) -> void:
	pass


func get_origin_world() -> Vector3:
	return get_grid_world_transform().origin

func get_basis_world() -> Basis:
	return get_grid_world_transform().basis

func world_to_grid(world_pos: Vector3) -> Vector3i:
	var grid_space := get_grid_world_transform().affine_inverse() * world_pos
	return Vector3i(
		roundi(grid_space.x / cell_size),
		roundi(grid_space.y / cell_size),
		roundi(grid_space.z / cell_size)
	)

func grid_to_world(grid_pos: Vector3i) -> Vector3:
	var grid_space := Vector3(grid_pos.x, grid_pos.y, grid_pos.z) * cell_size
	return get_grid_world_transform() * grid_space

## Celda que contiene un punto del mundo (floor; para puntos interiores, no esquinas).
func world_to_cell(world_pos: Vector3) -> Vector3i:
	var grid_space := get_grid_world_transform().affine_inverse() * world_pos
	return Vector3i(
		floori(grid_space.x / cell_size),
		floori(grid_space.y / cell_size),
		floori(grid_space.z / cell_size)
	)


func place_block(grid_pos: Vector3i, block_data: BlockData, rotation_basis: Basis, world_transform: Transform3D,
	material_id: String = "", mirror_data: Dictionary = {}) -> bool:

	if _blocks.has(grid_pos):
		return false
	_begin_shape_edit()
	var placed := _place_block(grid_pos, block_data, rotation_basis, world_transform, material_id, mirror_data)
	_end_shape_edit()
	return placed


func _place_block(grid_pos: Vector3i, block_data: BlockData, rotation_basis: Basis, world_transform: Transform3D,
	material_id: String, mirror_data: Dictionary) -> bool:
	var naval_shape: Dictionary = mirror_data.get("naval_shape", {})
	if not naval_shape.is_empty():
		block_data = NavalHullMesh.block_data(block_data, naval_shape)

	var node: Node3D = null
	if not ChunkMeshBuilder._is_solid(block_data.block_id):
		node = _create_block_node(grid_pos, block_data.for_material(material_id), rotation_basis, world_transform)
		if not node:
			return false
		node.set_meta("buoyant", material_is_buoyant(material_id))
		_apply_collision_mirror(node, mirror_data)

	_blocks[grid_pos] = {
		"block_id": block_data.block_id,
		"rotation_basis": rotation_basis,
		"node": node,
		"material_id": material_id,
		"mirrored": mirror_data.get("mirrored", false),
		"mirror_axis": mirror_data.get("mirror_axis", -1),
	}
	if not naval_shape.is_empty():
		_blocks[grid_pos]["naval_shape"] = naval_shape

	var chunk := _chunk_of(grid_pos)
	if not _chunk_blocks.has(chunk):
		_chunk_blocks[chunk] = {}
	_chunk_blocks[chunk][grid_pos] = true
	_total_volume += _cell_volume() * _info_volume_factor(_blocks[grid_pos])
	_total_mass += _block_mass(_blocks[grid_pos])
	edit_version += 1

	if material_id != "" and not mesh_materials.has(material_id):
		if block_data.material_override:
			mesh_materials[material_id] = block_data.material_override

	_on_block_placed_hook(grid_pos)
	_request_rebuild(grid_pos)
	block_placed.emit(grid_pos, block_data.block_id)

	return true


## Margen de las formas de colisión de los bloques. Jolt usa el margen como radio de redondeo de
## aristas y vértices (4 cm por defecto): entre dos bloques vecinos quedaba un surco, y el canto
## redondeado del siguiente se le presentaba al jugador más empinado que floor_max_angle. Subiendo
## una rampa de 45° se atascaba en cada junta y StepUpSystem lo levantaba a saltos.
const COLLISION_MARGIN := 0.0


## La malla refleja el eje local antes de girar. La física necesita la misma reflexión en
## los puntos convexos: una escala negativa del CollisionShape3D no sirve en Jolt.
static func _apply_collision_mirror(node: Node3D, mirror_data: Dictionary) -> void:
	if not mirror_data.get("mirrored", false):
		return
	var axis: int = mirror_data.get("mirror_axis", -1)
	if axis < 0 or axis > 2:
		return
	var collider := node as CollisionShape3D
	if collider == null:
		collider = node.get_child(0) as CollisionShape3D if node.get_child_count() > 0 else null
	if collider == null or not collider.shape is ConvexPolygonShape3D:
		return
	var shape := collider.shape.duplicate() as ConvexPolygonShape3D
	var points := shape.points
	for i in points.size():
		points[i][axis] = -points[i][axis]
	shape.points = points
	collider.shape = shape


func remove_block(grid_pos: Vector3i) -> Dictionary:
	if not _blocks.has(grid_pos):
		return {}
	_begin_shape_edit()
	var info := _remove_block(grid_pos)
	_end_shape_edit()
	return info


func _remove_block(grid_pos: Vector3i) -> Dictionary:
	# Copia: el diccionario del bloque puede estar leyéndolo un hilo de mallado (ChunkMeshJobs).
	var info: Dictionary = _blocks[grid_pos].duplicate()
	_drop_node(info["node"])

	var detached: Array = []
	var detached_data: Array = []
	for key: String in _props.keys():
		if _props[key]["cell"] == grid_pos:
			var prop_info := remove_prop(key)
			detached.append(prop_info["item_id"])
			detached_data.append({"item_id": prop_info["item_id"], "state": prop_info.get("state", {}).duplicate(true)})
	info["detached_props"] = detached
	info["detached_prop_data"] = detached_data

	_blocks.erase(grid_pos)
	var chunk := _chunk_of(grid_pos)
	if _chunk_blocks.has(chunk):
		_chunk_blocks[chunk].erase(grid_pos)
	_total_volume = maxf(0.0, _total_volume - _cell_volume() * _info_volume_factor(info))
	_total_mass = maxf(0.0, _total_mass - _block_mass(info))
	edit_version += 1

	_on_block_removed_hook(info)
	_request_rebuild(grid_pos)
	block_removed.emit(grid_pos)
	return info


## Saca un bloque de la grid SIN destruir su nodo de colisión ni desanclar sus props, para
## moverlo a otra grid (separación en piezas). El nodo, si lo hay, queda vivo y a cargo del
## llamante, que debe re-emparentarlo. Devuelve la info del bloque, lista para attach_block.
func detach_block(grid_pos: Vector3i) -> Dictionary:
	if not _blocks.has(grid_pos):
		return {}

	_begin_shape_edit()
	var info: Dictionary = _blocks[grid_pos]
	_blocks.erase(grid_pos)
	var chunk := _chunk_of(grid_pos)
	if _chunk_blocks.has(chunk):
		_chunk_blocks[chunk].erase(grid_pos)
	_total_volume = maxf(0.0, _total_volume - _cell_volume() * _info_volume_factor(info))
	_total_mass = maxf(0.0, _total_mass - _block_mass(info))
	edit_version += 1

	_on_block_removed_hook(info)
	_request_rebuild(grid_pos)
	block_removed.emit(grid_pos)
	_end_shape_edit()
	return info


## Inserta un bloque ya construido (el que devuelve detach_block) conservando su nodo.
func attach_block(grid_pos: Vector3i, info: Dictionary) -> void:
	if info.is_empty() or _blocks.has(grid_pos):
		return
	_begin_shape_edit()
	_attach_block(grid_pos, info)
	_end_shape_edit()


func _attach_block(grid_pos: Vector3i, info: Dictionary) -> void:
	_blocks[grid_pos] = info
	var chunk := _chunk_of(grid_pos)
	if not _chunk_blocks.has(chunk):
		_chunk_blocks[chunk] = {}
	_chunk_blocks[chunk][grid_pos] = true
	_total_volume += _cell_volume() * _info_volume_factor(info)
	_total_mass += _block_mass(info)
	edit_version += 1

	_on_block_placed_hook(grid_pos)
	_request_rebuild(grid_pos)
	block_placed.emit(grid_pos, info["block_id"])


## Claves de los props anclados a cualquiera de las celdas dadas (Dictionary[Vector3i, true]).
## De una pasada sobre los props, no una por celda.
func get_prop_keys_in_cells(cells: Dictionary) -> Array:
	var out: Array = []
	for key: String in _props:
		if cells.has(_props[key]["cell"]):
			out.append(key)
	return out


## Saca un prop sin destruir su nodo, para moverlo a otra grid. Ver detach_block.
func detach_prop(key: String) -> Dictionary:
	if not _props.has(key):
		return {}
	var info: Dictionary = _props[key]
	_props.erase(key)
	props_changed.emit()
	return info


## Inserta un prop ya construido (el que devuelve detach_prop) conservando su nodo.
func attach_prop(key: String, info: Dictionary) -> void:
	if not info.is_empty():
		_props[key] = info
		props_changed.emit()


static func prop_key(cell: Vector3i, face: Vector3i) -> String:
	return "%d,%d,%d|%d,%d,%d" % [cell.x, cell.y, cell.z, face.x, face.y, face.z]


func has_prop(cell: Vector3i, face: Vector3i) -> bool:
	return _props.has(prop_key(cell, face))


## Coloca un prop (escena de item) anclado a la cara de un bloque. local_transform está en
## espacio de grid, con el origen en el punto de apoyo y +Y a lo largo del prop.
func place_prop(cell: Vector3i, face: Vector3i, item_id: StringName, local_transform: Transform3D,
		state: Dictionary = {}) -> bool:
	var key := prop_key(cell, face)
	if _props.has(key):
		return false

	var item: ItemData = ItemCatalog.get_item(item_id)
	if not item or item.scene_path == "":
		return false
	if item.get_trait(SailTrait) != null and (face != Vector3i.UP or not _blocks.has(cell)):
		return false

	state = state.duplicate(true)
	var collider_size := item.placed_collider_size
	if item.get_trait(SailTrait) != null:
		state["design"] = SailDesign.from_state(state)
		collider_size = SailDesign.collider_size(state["design"])
	elif item_id == RopeLadder.ITEM:
		state["length"] = RopeLadder.clamp_length(float(state.get("length", RopeLadder.MIN_LENGTH)))
		collider_size = RopeLadder.collider_size(state["length"])
	elif item.get_trait(DoorTrait) != null:
		# Una puerta o una trampilla se mide en celdas de la grid en la que va.
		state["cell"] = cell_size
		state.merge(DoorDesign.normalize(state, item_id), true)
		collider_size = WoodenDoor.collider_size(DoorDesign.cells(state), cell_size)
	var center_offset := Vector3(0, collider_size.y * 0.5, 0)
	var anchor_local := local_transform * Transform3D(Basis.IDENTITY, center_offset)
	var anchor := _create_prop_anchor(key, anchor_local, collider_size, item.placed_solid)
	if not anchor:
		return false

	var visual := (load(item.scene_path) as PackedScene).instantiate() as Node3D
	if visual is HideSailVisual:
		visual.configure(state["design"])
	visual.position = -center_offset
	anchor.add_child(visual)
	if visual.has_method("restore_prop_state"):
		visual.restore_prop_state(state)

	_props[key] = {
		"item_id": item_id,
		"cell": cell,
		"face": face,
		"local_transform": local_transform,
		"center": center_offset,
		"node": anchor,
		"state": state.duplicate(true),
	}
	props_changed.emit()
	return true


## Mueve un prop puesto sin cambiar dónde está puesto (lo que se guarda): [pose] va en su marco, como
## su local_transform. Gira con él su collider. La hoja de una puerta al abrirse (WoodenDoor).
func pose_prop(key: String, pose: Transform3D) -> void:
	var info: Dictionary = _props.get(key, {})
	var node: Node3D = info.get("node")
	if node == null or not is_instance_valid(node):
		return
	node.transform = _prop_anchor_transform(info["local_transform"] * pose
		* Transform3D(Basis.IDENTITY, info.get("center", Vector3.ZERO)))


## Cambia el estado que se guarda de un prop (una puerta abierta o cerrada). No cuenta como tocar la
## construcción: no emite props_changed.
func set_prop_state(key: String, state: Dictionary) -> void:
	if _props.has(key):
		_props[key]["state"] = state.duplicate(true)


## Elimina un prop por su clave; devuelve su info (con item_id) o {} si no existe.
func remove_prop(key: String) -> Dictionary:
	if not _props.has(key):
		return {}
	var info: Dictionary = _props[key]
	_drop_node(info["node"])
	_props.erase(key)
	props_changed.emit()
	return info


func get_all_props() -> Dictionary:
	return _props


func _serialize_props() -> Dictionary:
	var out: Dictionary = {}
	for key: String in _props:
		var info: Dictionary = _props[key]
		out[key] = {
			"item_id": str(info["item_id"]),
			"cell": _vec3i_to_array(info["cell"]),
			"face": _vec3i_to_array(info["face"]),
			"local_transform": _transform_to_array(info["local_transform"]),
		}
		if not info.get("state", {}).is_empty():
			out[key]["state"] = info["state"].duplicate(true)
	return out


func _deserialize_props(props_data: Dictionary) -> void:
	for key in props_data:
		var pd: Dictionary = props_data[key]
		place_prop(
			_array_to_vec3i(pd.get("cell", [])),
			_array_to_vec3i(pd.get("face", [])),
			StringName(pd.get("item_id", "")),
			_array_to_transform(pd.get("local_transform", [])),
			pd.get("state", {})
		)


## Suspende los rebuilds de mesh durante una edición masiva de bloques.
func begin_bulk_edit() -> void:
	_suppress_rebuild = true
	if not _bulk_shape_edit:
		_bulk_shape_edit = true
		_begin_shape_edit()

## Termina la edición masiva y reconstruye todos los chunks de una vez. Con [now] a false no reconstruye
## ninguno: devuelve los chunks para reconstruirlos con rebuild_chunk de uno en uno, repartidos en
## varios fotogramas (las casas de los poblados, SettlementManager).
func end_bulk_edit(now: bool = true) -> Array:
	_suppress_rebuild = false
	var chunks := _resync_chunks()
	if now:
		for chunk: Vector3i in chunks:
			_rebuild_chunk_now(chunk)
	if _bulk_shape_edit:
		_bulk_shape_edit = false
		_end_shape_edit()
	return chunks


## Reconstruye la malla y la colisión de un chunk (de los que devuelve end_bulk_edit(false)).
func rebuild_chunk(chunk: Vector3i) -> void:
	_begin_shape_edit()
	_rebuild_chunk_now(chunk)
	_end_shape_edit()


## Alta inicial de una grid vacía mediante place_block. Esa ruta ya mantuvo el índice,
## volumen y masa. Si hubo otra edición o falló algún bloque, descarta el premallado.
func finish_prepared_build(count: int, prepared: Dictionary) -> void:
	if edit_version != count or _blocks.size() != count:
		end_bulk_edit()
		return
	_suppress_rebuild = false
	_begin_shape_edit()
	for chunk: Vector3i in _chunk_blocks:
		var mesh := ChunkMeshBuilder.commit_surfaces(prepared[chunk].surfaces, mesh_materials)
		_install_chunk(chunk, mesh, prepared[chunk].boxes)
	_end_shape_edit()
	if _bulk_shape_edit:
		_bulk_shape_edit = false
		_end_shape_edit()


## Acumula los rebuilds de las ediciones siguientes en vez de ejecutarlos uno a uno. A diferencia
## de begin_bulk_edit, al cerrar solo se reconstruyen los chunks tocados, no la grid entera.
func begin_batch_edit() -> void:
	_batch_depth += 1
	_begin_shape_edit()

## Cierra el batch y reconstruye de una vez los chunks marcados.
func end_batch_edit() -> void:
	_batch_depth = maxi(0, _batch_depth - 1)
	if _batch_depth == 0:
		var dirty := _dirty_chunks
		_dirty_chunks = {}
		for chunk: Vector3i in dirty:
			_rebuild_chunk(chunk)
	_end_shape_edit()


## Chunk (coordenadas de chunk) al que pertenece una celda.
static func _chunk_of(grid_pos: Vector3i) -> Vector3i:
	return Vector3i(grid_pos.x >> CHUNK_SHIFT, grid_pos.y >> CHUNK_SHIFT, grid_pos.z >> CHUNK_SHIFT)


func _cell_volume() -> float:
	return cell_size * cell_size * cell_size

## Fracción de la celda que ocupa el bloque (cubo entero; rampas/esquinas aproximadas a la mitad).
static func _block_volume_factor(block_id: int) -> float:
	if block_id == 6 or block_id == 7:
		return ThatchRoofMesh.volume_factor(block_id == 7)
	if block_id in ThatchRoofMesh.HIP_IDS:
		return ThatchRoofMesh.piece_volume(block_id)
	if block_id == 8:
		return BlockMeshGenerator.PANE_TRIANGLE_THICKNESS * 0.5
	var carpentry := BlockMeshGenerator.carpentry_volume(block_id)
	if carpentry >= 0.0:
		return carpentry
	return 1.0 if ChunkMeshBuilder._is_solid(block_id) else 0.5


static func _info_volume_factor(info: Dictionary) -> float:
	if info.has("naval_shape"):
		return float(info["naval_shape"]["volume"])
	return _block_volume_factor(info["block_id"])


static func block_data_for_info(info: Dictionary) -> BlockData:
	var block := BlockDatabase.get_block(int(info["block_id"]))
	if block and info.has("naval_shape"):
		return NavalHullMesh.block_data(block, info["naval_shape"])
	return block

## Volumen estanco de los bloques (m³), para flotación. No incluye los huecos del casco.
func get_total_volume() -> float:
	return _total_volume


## Masa de construcción (kg), agregada al editar para que no se recorran los bloques cada tick.
func get_total_mass() -> float:
	return _total_mass


func _block_mass(info: Dictionary) -> float:
	var volume := _cell_volume() * _info_volume_factor(info)
	var material := BlockDatabase.get_material_by_id(str(info.get("material_id", "")))
	return material.get_mass_for_volume(volume) if material else volume * BuildMaterial.DEFAULT_DENSITY


static func material_is_buoyant(material_id: String) -> bool:
	var material := BlockDatabase.get_material_by_id(material_id)
	return material != null and material.buoyant


## Reconstruye solo los chunks afectados por la edición de una celda (el suyo y los
## vecinos con bloques adyacentes, cuyas caras de frontera pueden cambiar). Dentro de un
## batch solo los marca, y los reconstruye end_batch_edit.
func _request_rebuild(grid_pos: Vector3i) -> void:
	if _suppress_rebuild:
		return

	var dirty: Dictionary = _dirty_chunks if _batch_depth > 0 else {}
	dirty[_chunk_of(grid_pos)] = true
	for neighbor in get_neighbors_of(grid_pos):
		if _blocks.has(neighbor):
			dirty[_chunk_of(neighbor)] = true

	if _batch_depth > 0:
		return

	for chunk: Vector3i in dirty:
		_rebuild_chunk(chunk)


## Rebuild completo: resincroniza chunks, volumen y masa desde _blocks y reconstruye todos.
func rebuild_mesh() -> void:
	_begin_shape_edit()
	for chunk: Vector3i in _resync_chunks():
		_rebuild_chunk_now(chunk)
	_end_shape_edit()


## Resincroniza chunks, volumen y masa desde _blocks y quita las mallas de los chunks vacíos. Devuelve
## los chunks con bloques, sin reconstruirlos.
func _resync_chunks() -> Array:
	_dirty_chunks.clear()
	_chunk_blocks.clear()
	_total_volume = 0.0
	_total_mass = 0.0
	for grid_pos: Vector3i in _blocks:
		var chunk := _chunk_of(grid_pos)
		if not _chunk_blocks.has(chunk):
			_chunk_blocks[chunk] = {}
		_chunk_blocks[chunk][grid_pos] = true
		_total_volume += _cell_volume() * _info_volume_factor(_blocks[grid_pos])
		_total_mass += _block_mass(_blocks[grid_pos])

	for chunk: Vector3i in _chunk_meshes.keys():
		if not _chunk_blocks.has(chunk):
			_free_chunk_mesh(chunk)
	# Un chunk con colisión pero aún sin su primera malla (en un hilo, ChunkMeshJobs).
	for chunk: Vector3i in _chunk_colliders.keys():
		if not _chunk_blocks.has(chunk):
			_free_chunk_mesh(chunk)
	return _chunk_blocks.keys()


## Tras editar: la colisión en el acto y la malla en un hilo (ChunkMeshJobs).
func _rebuild_chunk(chunk: Vector3i) -> void:
	if not async_meshing:
		_rebuild_chunk_now(chunk)
		return
	var positions: Dictionary = _chunk_blocks.get(chunk, {})
	if positions.is_empty():
		_chunk_blocks.erase(chunk)
		_free_chunk_colliders(chunk)
	else:
		_install_colliders(chunk, chunk_boxes(_blocks, positions))
	ChunkMeshJobs.request(self, chunk)


## Malla y colisión en el acto: cargar, ediciones masivas, las casas de los poblados.
func _rebuild_chunk_now(chunk: Vector3i) -> void:
	var positions: Dictionary = _chunk_blocks.get(chunk, {})
	if positions.is_empty():
		_chunk_blocks.erase(chunk)
		_free_chunk_mesh(chunk)
		return

	var mesh := ChunkMeshBuilder.build_mesh(_blocks, cell_size, _get_mesh_local_transform(), mesh_materials, positions)
	_install_chunk(chunk, mesh, chunk_boxes(_blocks, positions))


## La malla de un chunk cuya colisión ya está puesta, en el acto (ChunkMeshJobs sin árbol de escena).
func _rebuild_chunk_mesh_now(chunk: Vector3i) -> void:
	var positions: Dictionary = _chunk_blocks.get(chunk, {})
	if positions.is_empty():
		_next_mesh_serial(chunk)
		_free_chunk_mesh_node(chunk)
		return
	_next_mesh_serial(chunk)
	_set_chunk_mesh(chunk, ChunkMeshBuilder.build_mesh(_blocks, cell_size, _get_mesh_local_transform(),
		mesh_materials, positions))


func _next_mesh_serial(chunk: Vector3i) -> int:
	var serial := int(_mesh_serial.get(chunk, 0)) + 1
	_mesh_serial[chunk] = serial
	return serial


## Si una malla pedida con [serial] en [epoch] sigue siendo la que toca, y hay dónde ponerla.
func _mesh_is_current(chunk: Vector3i, serial: int, epoch: int) -> bool:
	return epoch == _mesh_epoch and int(_mesh_serial.get(chunk, 0)) == serial and _mesh_parent_alive()


## Si el nodo del que cuelgan las mallas sigue vivo (el cuerpo de una grid dinámica puede haberse ido).
func _mesh_parent_alive() -> bool:
	return true


## Al preparar en otro hilo, la flotabilidad se resuelve antes en el hilo principal.
## Se separan las cajas flotantes para no dar empuje a toda una caja de madera y piedra.
static func chunk_boxes(blocks: Dictionary, positions: Dictionary, buoyancy: Variant = null) -> Array[Dictionary]:
	var groups: Array[Dictionary] = [{}, {}]
	for grid_pos: Vector3i in positions:
		var info: Dictionary = blocks[grid_pos]
		if ChunkMeshBuilder._is_solid(info.block_id):
			var id := str(info.get("material_id", ""))
			var floats: bool = material_is_buoyant(id) if buoyancy == null else buoyancy.get(id, false)
			groups[0 if floats else 1][grid_pos] = true
	var boxes: Array[Dictionary] = []
	for group in groups.size():
		for box: Dictionary in GridColliderBuilder.merge_boxes(groups[group]):
			box["buoyant"] = group == 0
			boxes.append(box)
	return boxes


## Reutiliza las formas de colisión existentes al editar. Crear y quitar cada forma del
## cuerpo en el servidor de física suponía la mayor parte del coste de un impacto.
func _install_chunk(chunk: Vector3i, mesh: ArrayMesh, boxes: Array[Dictionary]) -> void:
	# Lo que hubiera en vuelo para este chunk ya es viejo.
	_next_mesh_serial(chunk)
	_set_chunk_mesh(chunk, mesh)
	_install_colliders(chunk, boxes)


func _set_chunk_mesh(chunk: Vector3i, mesh: ArrayMesh) -> void:
	var instance := _ensure_chunk_mesh_node(chunk)
	instance.mesh = mesh
	instance.material_override = null


func _install_colliders(chunk: Vector3i, boxes: Array[Dictionary]) -> void:
	var parent := _get_collision_parent()
	if boxes.is_empty() or not parent:
		_free_chunk_colliders(chunk)
		return
	# El cuerpo de una grid estática nace con su primera caja, ya con la edición abierta.
	_ensure_shape_hold()

	var existing: Array = _chunk_colliders.get(chunk, [])
	var shapes: Array = []
	for box: Dictionary in boxes:
		var collider: CollisionShape3D = null
		if shapes.size() < existing.size() and is_instance_valid(existing[shapes.size()]):
			collider = existing[shapes.size()]
		else:
			collider = CollisionShape3D.new()
			collider.shape = BoxShape3D.new()
			collider.shape.margin = COLLISION_MARGIN
			collider.set_meta("grid_id", grid_id)
			parent.add_child(collider)

		(collider.shape as BoxShape3D).size = Vector3(box["size"]) * cell_size
		collider.set_meta("buoyant", box["buoyant"])
		collider.position = (Vector3(box["pos"]) + Vector3(box["size"]) * 0.5) * cell_size
		shapes.append(collider)

	for i in range(shapes.size(), existing.size()):
		_drop_node(existing[i])

	_chunk_colliders[chunk] = shapes


func _free_chunk_colliders(chunk: Vector3i) -> void:
	for collider: CollisionShape3D in _chunk_colliders.get(chunk, []):
		_drop_node(collider)
	_chunk_colliders.erase(chunk)


func _ensure_chunk_mesh_node(chunk: Vector3i) -> MeshInstance3D:
	var existing: MeshInstance3D = _chunk_meshes.get(chunk, null)
	if existing and is_instance_valid(existing):
		return existing

	var instance := MeshInstance3D.new()
	instance.name = "GridMesh_%s_%d_%d_%d" % [grid_id, chunk.x, chunk.y, chunk.z]
	instance.gi_mode = GeometryInstance3D.GI_MODE_STATIC
	instance.transform = _get_mesh_local_transform()
	# La nieve se posa en los tejados y en lo alto de los muros (SnowSurfaces).
	instance.add_to_group(SnowSurfaces.GROUP)

	var parent := _get_mesh_parent()
	if parent:
		parent.add_child(instance)

	_chunk_meshes[chunk] = instance
	return instance


func _free_chunk_mesh(chunk: Vector3i) -> void:
	_next_mesh_serial(chunk)
	_free_chunk_mesh_node(chunk)
	_free_chunk_colliders(chunk)


func _free_chunk_mesh_node(chunk: Vector3i) -> void:
	var instance: MeshInstance3D = _chunk_meshes.get(chunk, null)
	if instance and is_instance_valid(instance):
		instance.queue_free()
	_chunk_meshes.erase(chunk)


func has_block(grid_pos: Vector3i) -> bool:
	return _blocks.has(grid_pos)

func get_block(grid_pos: Vector3i) -> Dictionary:
	return _blocks.get(grid_pos, {})

func get_block_count() -> int:
	return _blocks.size()

## Si [test] acepta alguna de las celdas de [size] m que pisa [box] (en el espacio de esa grid).
static func any_cell_in(box: AABB, size: float, test: Callable) -> bool:
	var low := Vector3i(((box.position + Vector3.ONE * 0.001) / size).floor())
	var high := Vector3i(((box.end - Vector3.ONE * 0.001) / size).floor())
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			for z in range(low.z, high.z + 1):
				if test.call(Vector3i(x, y, z)):
					return true
	return false


func get_all_blocks() -> Dictionary:
	return _blocks


## Los MeshInstance3D de sus chunks (las miniaturas de los blueprints los copian tal cual).
func get_chunk_mesh_instances() -> Array[MeshInstance3D]:
	# Las mallas que estén haciéndose en un hilo, ya.
	ChunkMeshJobs.flush()
	var out: Array[MeshInstance3D] = []
	for instance: MeshInstance3D in _chunk_meshes.values():
		if is_instance_valid(instance) and instance.mesh:
			out.append(instance)
	return out

func get_neighbors_of(grid_pos: Vector3i) -> Array[Vector3i]:
	return [
		grid_pos + Vector3i(1, 0, 0),
		grid_pos + Vector3i(-1, 0, 0),
		grid_pos + Vector3i(0, 1, 0),
		grid_pos + Vector3i(0, -1, 0),
		grid_pos + Vector3i(0, 0, 1),
		grid_pos + Vector3i(0, 0, -1),
	]


## Energía que cuesta romper un bloque intacto: su dureza (o la nominal) por el volumen que
## ocupa. Es también la vida completa de la que parte, ya que hp va normalizada a 0..1.
func impact_cost(block_id: int, info: Dictionary = {}) -> float:
	var toughness := DEFAULT_IMPACT_TOUGHNESS
	var block_data: BlockData = BlockDatabase.get_block(block_id)
	if block_data and block_data.impact_toughness > 0.0:
		toughness = block_data.impact_toughness
	var volume := _info_volume_factor(info) if not info.is_empty() else _block_volume_factor(block_id)
	return toughness * _cell_volume() * volume


## Destruye bloques alrededor de un punto del mundo gastando hasta 'energy' julios, de dentro
## hacia fuera; un bloque que no se pueda pagar detiene la propagación. Devuelve
## {spent, destroyed: [{grid_pos, block_id, world_pos}]}. Conviene envolverla en
## begin_batch_edit/end_batch_edit: si no, cada bloque dispara su propio rebuild de chunk.
func damage_sphere(world_center: Vector3, energy: float, radius_meters: float = 0.0) -> Dictionary:
	var destroyed: Array = []
	if energy <= 0.0 or _blocks.is_empty():
		return {"spent": 0.0, "destroyed": destroyed}

	var xform := get_grid_world_transform()
	var center := (xform.affine_inverse() * world_center) / cell_size

	# Con radio explícito (un proyectil, que tiene su propio tamaño) manda ese. Sin él —el caso de
	# una colisión, que no tiene tamaño— sale del presupuesto: una esfera con tantas celdas como el
	# impacto puede pagar a dureza nominal, para que un golpe pequeño no barra el radio máximo.
	# El mínimo de una celda existe para que un proyectil diminuto rompa al menos lo que toca.
	var radius: float
	if radius_meters > 0.0:
		radius = clampf(radius_meters / cell_size, 1.0, float(IMPACT_MAX_RADIUS_CELLS))
	else:
		var affordable := maxf(energy / maxf(DEFAULT_IMPACT_TOUGHNESS * _cell_volume(), 0.001), 1.0)
		radius = clampf(pow(affordable * 0.75 / PI, 1.0 / 3.0) + 0.5, 1.0, float(IMPACT_MAX_RADIUS_CELLS))
	var radius_sq := radius * radius

	var lo := Vector3i((center - Vector3.ONE * radius).floor())
	var hi := Vector3i((center + Vector3.ONE * radius).ceil())

	# Se recorre la caja envolvente o el diccionario de bloques, lo que sea menor. Con radios
	# grandes la caja son cientos de miles de celdas casi todas vacías (101³ a radio 50), mientras
	# que un barco entero son unos miles de bloques.
	var box_cells := (hi.x - lo.x + 1) * (hi.y - lo.y + 1) * (hi.z - lo.z + 1)
	var candidates := PackedVector4Array()
	if box_cells <= _blocks.size():
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				for z in range(lo.z, hi.z + 1):
					var cell := Vector3i(x, y, z)
					if not _blocks.has(cell):
						continue
					var dist_sq := (Vector3(cell) + Vector3.ONE * 0.5 - center).length_squared()
					if dist_sq <= radius_sq:
						candidates.append(Vector4(dist_sq, cell.x, cell.y, cell.z))
	else:
		for cell: Vector3i in _blocks:
			var dist_sq := (Vector3(cell) + Vector3.ONE * 0.5 - center).length_squared()
			if dist_sq <= radius_sq:
				candidates.append(Vector4(dist_sq, cell.x, cell.y, cell.z))

	# Orden nativo: Vector4 compara lexicográficamente, así que la distancia (componente x) manda.
	# Un sort_custom con lambda cuesta una llamada de GDScript por comparación.
	candidates.sort()

	var budget := energy
	var damaged := 0
	for entry: Vector4 in candidates:
		# El tope acota el coste del frame pase lo que pase con la energía.
		if budget <= 0.0 or destroyed.size() >= IMPACT_MAX_BLOCKS:
			break

		var cell := Vector3i(int(entry.y), int(entry.z), int(entry.w))
		var info: Dictionary = _blocks[cell]
		var block_id: int = info["block_id"]
		var full := impact_cost(block_id, info)
		var hp: float = info.get("hp", 1.0)

		# El presupuesto se gasta mellando: lo que no llega a romper el bloque se queda dentro de
		# él, así que los golpes flojos repetidos acaban tirándolo. Un bloque que aguanta absorbe
		# toda la energía y corta la propagación, igual que antes.
		var spend := minf(budget, hp * full)
		budget -= spend
		var new_hp := hp - spend / maxf(full, 0.001)

		if new_hp > 0.001:
			# Un bloque nuevo y no el mismo tocado: un hilo de mallado puede estar leyéndolo.
			info = info.duplicate()
			info["hp"] = new_hp
			_blocks[cell] = info
			damaged += 1
			# Reconstruir solo al cambiar de escalón: si no, cada roce repinta el chunk entero.
			if ChunkMeshBuilder.damage_step(new_hp) != ChunkMeshBuilder.damage_step(hp):
				_request_rebuild(cell)
			continue

		var world_pos := xform * ((Vector3(cell) + Vector3.ONE * 0.5) * cell_size)
		# El material viaja con el destruido: al emitirse el impacto el bloque ya no existe, y
		# sondear su hueco despues no encuentra nada con lo que elegir el sonido.
		var removed := remove_block(cell)
		if removed.is_empty():
			continue
		destroyed.append({"grid_pos": cell, "block_id": block_id, "world_pos": world_pos,
			"material_id": removed.get("material_id", "")})

	return {"spent": energy - budget, "destroyed": destroyed, "damaged": damaged}


## Devuelve a un bloque dañado toda su vida. false si no hay bloque o ya estaba entero.
func repair_block(grid_pos: Vector3i) -> bool:
	if not _blocks.has(grid_pos):
		return false
	var info: Dictionary = _blocks[grid_pos]
	var hp: float = info.get("hp", 1.0)
	if hp >= 1.0:
		return false
	info = info.duplicate()
	info.erase("hp")
	_blocks[grid_pos] = info
	if ChunkMeshBuilder.damage_step(hp) != ChunkMeshBuilder.damage_step(1.0):
		_request_rebuild(grid_pos)
	return true


## Apunta que es la grid [index] del blueprint [bp_name], con sus celdas desplazadas [offset] (m).
func set_source_blueprint(bp_name: String, index: int, offset: Vector3) -> void:
	source_blueprint = {"name": bp_name, "index": index, "offset": _vec3_to_array(offset)}


func distance_to(world_pos: Vector3) -> float:
	return get_origin_world().distance_to(world_pos)


func clear() -> void:
	_begin_shape_edit()
	for grid_pos in _blocks.keys():
		_drop_node(_blocks[grid_pos]["node"])
	_blocks.clear()

	for key: String in _props:
		_drop_node(_props[key]["node"])
	_props.clear()
	props_changed.emit()

	for chunk: Vector3i in _chunk_meshes.keys():
		_free_chunk_mesh(chunk)
	# Colisiones de chunks que aún esperaban su primera malla.
	for chunk: Vector3i in _chunk_colliders.keys():
		_free_chunk_colliders(chunk)
	_mesh_epoch += 1
	ChunkMeshJobs.forget(self)
	_chunk_blocks.clear()
	_dirty_chunks.clear()
	_batch_depth = 0
	_total_volume = 0.0
	_total_mass = 0.0
	_end_shape_edit()

func is_same_origin_basis(other: GridBase) -> bool:
	return false


static func _transform_to_array(t: Transform3D) -> Array:
	var b := t.basis
	var o := t.origin
	return [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z, o.x, o.y, o.z]

static func _array_to_transform(a: Array) -> Transform3D:
	if a.size() < 12:
		return Transform3D.IDENTITY
	return Transform3D(
		Basis(Vector3(a[0], a[1], a[2]), Vector3(a[3], a[4], a[5]), Vector3(a[6], a[7], a[8])),
		Vector3(a[9], a[10], a[11])
	)

static func _vec3_to_array(v: Vector3) -> Array:
	return [v.x, v.y, v.z]

static func _array_to_vec3(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])

static func _vec3i_to_array(v: Vector3i) -> Array:
	return [v.x, v.y, v.z]

static func _array_to_vec3i(a: Array) -> Vector3i:
	if a.size() < 3:
		return Vector3i.ZERO
	return Vector3i(int(a[0]), int(a[1]), int(a[2]))

static func _basis_to_array(b: Basis) -> Array:
	return [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z]

static func _array_to_basis(a: Array) -> Basis:
	return Basis(
		Vector3(a[0], a[1], a[2]),
		Vector3(a[3], a[4], a[5]),
		Vector3(a[6], a[7], a[8])
	)
