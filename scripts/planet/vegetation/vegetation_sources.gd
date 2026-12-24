@tool
class_name VegetationSources
extends RefCounted

## De la escena de una planta, un árbol o una roca a lo que se siembra: sus mallas por LOD, su colisión y
## la escena de una suelta. Los árboles ya generados salen de TreeCache.

const TreeCache := preload("res://scripts/planet/tree_cache.gd")


static func load_item(i: int, item) -> Dictionary:
	# Un árbol ya generado no se instancia: solo crear su Tree3D cuesta ~0,4 s.
	var cached_tree := TreeCache.fetch(str(item.scene))
	if not cached_tree.is_empty():
		cached_tree.perch_data = TreePerchBaker.bake(cached_tree.mesh, cached_tree.perch_points)
		return _tree_shared_data(cached_tree)

	var scene: PackedScene = load(item.scene)
	var scene_instantiated: Node = scene.instantiate()
	var source_node = scene_instantiated.get_child(0)

	var result: Dictionary = {
		"packed_scene": null,
		"effective_mesh": null,
		"registered_scene": null,
		"lod_meshes": [],
		"collision_shapes": [],
	}

	if source_node is MeshInstance3D:
		result.packed_scene = scene
		result.effective_mesh = (source_node as MeshInstance3D).mesh
		if item.has("understory_lods") and source_node.has_method("bake_lods"):
			result.lod_meshes = source_node.bake_lods()
		if item.has("material_type"):
			result.registered_scene = scene_instantiated
		else:
			scene_instantiated.queue_free()

	elif source_node is Tree3D or source_node is Bush3D:
		var tree_data := pack_tree(scene_instantiated, source_node)
		scene_instantiated.queue_free()
		if source_node is Tree3D:
			TreeCache.store(str(item.scene), tree_data)
		return _tree_shared_data(tree_data)

	elif source_node is ProceduralRock:
		var rock_data := _pack_rock(scene_instantiated, source_node)
		scene_instantiated.queue_free()
		result.packed_scene = rock_data.scene
		result.effective_mesh = rock_data.mesh
		result.registered_scene = rock_data.scene.instantiate()
	else:
		push_error("Tipo de vegetación desconocido en item %d: %s" % [i, source_node])
		scene_instantiated.queue_free()
		return {}

	return result


## [tree]: lo que devuelve pack_tree, recién hecho o de TreeCache.
static func _tree_shared_data(tree: Dictionary) -> Dictionary:
	return {
		"packed_scene": tree.scene,
		"effective_mesh": tree.mesh,
		"registered_scene": tree.scene.instantiate(),
		"lod_meshes": tree.lod_meshes,
		"collision_shapes": tree.collision_shapes,
		"perch_data": tree.perch_data,
	}


static func pack_tree(scene_instantiated: Node, tree3d) -> Dictionary:
	var trunk: MeshInstance3D = tree3d.get_trunk_instance()
	var twig: MeshInstance3D = tree3d.get_twig_instance()

	var lod_meshes: Array = []
	var combined_mesh: ArrayMesh
	if tree3d is Tree3D:
		lod_meshes = TreeCrownShading.bake_lods(tree3d, scene_instantiated.scene_file_path.get_file().get_basename())
		combined_mesh = lod_meshes[0]
	else:
		combined_mesh = ArrayMesh.new()
		if trunk and trunk.mesh:
			combined_mesh.add_surface_from_arrays(
				Mesh.PRIMITIVE_TRIANGLES, trunk.mesh.surface_get_arrays(0))
			var trunk_mat = tree3d.get_material_trunk()
			if trunk_mat:
				combined_mesh.surface_set_material(combined_mesh.get_surface_count() - 1, trunk_mat)
		if twig and twig.mesh:
			var twig_mesh: Mesh = twig.mesh
			for i in range(twig_mesh.get_surface_count()):
				combined_mesh.add_surface_from_arrays(
					Mesh.PRIMITIVE_TRIANGLES, twig_mesh.surface_get_arrays(i))
				var dst_idx := combined_mesh.get_surface_count() - 1
				var twig_mats := _twig_materials(tree3d)
				if i < twig_mats.size() and twig_mats[i] != null:
					combined_mesh.surface_set_material(dst_idx, twig_mats[i])


	var new_root := scene_instantiated.duplicate(4) as Node3D
	var tree_mesh_child := MeshInstance3D.new()
	tree_mesh_child.name = "TreeMesh"
	tree_mesh_child.mesh = combined_mesh
	new_root.add_child(tree_mesh_child)
	tree_mesh_child.owner = new_root

	var collision_child: CollisionShape3D
	if tree3d is Tree3D and tree3d.shape in [Tree3D.SHAPE_BRANCHING, Tree3D.SHAPE_PALM]:
		# Solo el tronco, del suelo a la copa: el cilindro con la altura de toda la malla,
		# centrado en el origen, dejaba media colisión bajo tierra y cortaba el paso bajo la copa.
		# El estípite de la palmera se curva hacia arriba (hasta 2-3 m en el ápice): un cilindro
		# recto hasta el penacho quedaría en el aire; llega a media altura.
		var height: float = tree3d.get_collision_height()
		if tree3d.shape == Tree3D.SHAPE_PALM:
			height *= 0.5
		var shape := CylinderShape3D.new()
		shape.height = height
		shape.radius = tree3d.get_collision_radius()
		collision_child = CollisionShape3D.new()
		collision_child.shape = shape
		collision_child.position.y = height * 0.5
	else:
		var col_radius: float = (tree3d.get_stem_origin_radius() * 1.1) if tree3d is Bush3D else (tree3d.trunk_max_radius * 1.1)
		collision_child = _build_tree_collision(trunk, col_radius)
	new_root.add_child(collision_child)
	_set_owner_recursive(collision_child, new_root)

	# collision_shapes = lista alternada [Shape3D, Transform3D, ...]
	var collision_shapes: Array = []
	if collision_child.shape != null:
		collision_shapes = [collision_child.shape, collision_child.transform]

	var tree_scene := PackedScene.new()
	var perch_data: Dictionary = {}
	var manual: Array[Vector3] = []
	if tree3d is Tree3D:
		for marker in scene_instantiated.find_children("BirdPerch*", "Marker3D", true, false):
			var xf := (marker as Node3D).transform
			var parent := marker.get_parent()
			while parent != scene_instantiated and parent is Node3D:
				xf = (parent as Node3D).transform * xf
				parent = parent.get_parent()
			manual.append(xf.origin)
		perch_data = TreePerchBaker.bake(combined_mesh, manual)
	var err := tree_scene.pack(new_root)
	if err != OK:
		push_error("No se pudo empaquetar el árbol: %s" % err)
	new_root.queue_free()

	return {
		"scene": tree_scene,
		"mesh": combined_mesh,
		"lod_meshes": lod_meshes,
		"collision_shapes": collision_shapes,
		"perch_data": perch_data,
		"perch_points": manual,
	}


## Devuelve el array de materiales del foliage según el tipo (Tree3D/Bush3D).
static func _twig_materials(tree3d) -> Array:
	if tree3d is Bush3D:
		var arr = tree3d.foliage_materials
		return arr if arr != null else []
	else:
		var arr = tree3d.twig_materials
		return arr if arr != null else []


static func _pack_rock(scene_instantiated: Node, rock_source: ProceduralRock) -> Dictionary:
	var rock: MeshInstance3D = rock_source.get_rock_instance()
	var new_root := scene_instantiated.duplicate(4) as Node3D
	var rock_child := rock.duplicate() as MeshInstance3D
	if rock_child.mesh:
		rock_child.mesh = rock_child.mesh.duplicate()
		rock_child.mesh.surface_set_material(0, rock_source.material_rock)
	new_root.add_child(rock_child)
	rock_child.owner = new_root

	var collision_child := _build_rock_collision(rock_child)
	new_root.add_child(collision_child)
	_set_owner_recursive(collision_child, new_root)

	var rock_scene := PackedScene.new()
	var err := rock_scene.pack(new_root)
	if err != OK:
		push_error("No se pudo empaquetar la roca: %s" % err)
	new_root.queue_free()

	return {
		"scene": rock_scene,
		"mesh": rock_child.mesh,
	}


static func _build_tree_collision(trunk_inst: MeshInstance3D, radius: float) -> CollisionShape3D:

	var aabb: AABB = trunk_inst.mesh.get_aabb()
	var height: float = aabb.size.y

	var shape := CylinderShape3D.new()
	shape.height = height
	shape.radius = radius
	var collision_shape: CollisionShape3D = CollisionShape3D.new()
	collision_shape.shape = shape

	return collision_shape


static func _build_rock_collision(rock_inst: MeshInstance3D) -> CollisionShape3D:
	var shape: ConvexPolygonShape3D = rock_inst.mesh.create_convex_shape(true, false)
	if shape == null:
		return null
	var collision_shape: CollisionShape3D = CollisionShape3D.new()
	collision_shape.shape = shape

	return collision_shape


static func _set_owner_recursive(node: Node, new_owner: Node) -> void:
	node.owner = new_owner
	for child in node.get_children():
		_set_owner_recursive(child, new_owner)


## Cilindro con el ancho y el alto de [mesh] (una mata), para encontrarla al recogerla.
static func pickup_shape(mesh: Mesh) -> Array:
	var box := mesh.get_aabb()
	var shape := CylinderShape3D.new()
	shape.radius = maxf(0.1, maxf(box.size.x, box.size.z) * 0.4)
	shape.height = maxf(0.1, box.size.y)
	return [shape, Transform3D(Basis.IDENTITY, Vector3(0.0, box.get_center().y, 0.0))]


## Si [scene] trae algo con física (un cuerpo o una forma de colisión): entonces el item necesita la
## escena para que el módulo saque sus formas.
static func has_physics(scene: PackedScene) -> bool:
	if scene == null:
		return false
	var state := scene.get_state()
	for i in state.get_node_count():
		var type := state.get_node_type(i)
		if type != &"" and (ClassDB.is_parent_class(type, &"CollisionObject3D") \
				or ClassDB.is_parent_class(type, &"CollisionShape3D")):
			return true
	return false
