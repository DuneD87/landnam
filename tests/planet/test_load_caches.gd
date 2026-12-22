extends Node

## Lo que se guarda para no rehacerlo en cada arranque (TreeCache y las mallas de RiverWater) tiene que
## ser idéntico a lo recién generado, y dejar de valer cuando cambia aquello de lo que sale.
##   godot --headless --path . res://tests/planet/test_load_caches.tscn

const TreeCache := preload("res://scripts/planet/tree_cache.gd")
const TREES := "res://scenes/planet/planet_items/vegetation/trees/"
const RIVER_CACHE := "user://maps/_test_river_water.bin"
const SEA_RADIUS := 1000.0

var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	for tree: String in ["pine_01", "kapok_01", "palm_01"]:
		_check_tree(TREES + tree + ".tscn")
	_check_rivers()
	print("test_load_caches: %d fallos" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["OK  " if ok else "FALLO", what])
	if not ok:
		_failures += 1


func _check_tree(path: String) -> void:
	var tree_name := path.get_file()
	var planet := Planet.new(VoxelLodTerrain.new())
	var root := (load(path) as PackedScene).instantiate()
	var fresh := planet._build_tree_packed_scene(root, root.get_child(0))
	root.free()
	TreeCache.store(path, fresh)
	var started := Time.get_ticks_usec()
	var saved := TreeCache.fetch(path)
	print("     %s leído en %.1f ms" % [tree_name, (Time.get_ticks_usec() - started) / 1000.0])
	_check(not saved.is_empty(), tree_name + ": se guarda y se lee")
	if saved.is_empty():
		return
	_check(saved.mesh != fresh.mesh and saved.mesh == saved.lod_meshes[0], tree_name + ": la malla es la de su LOD0")
	_check(saved.lod_meshes.size() == fresh.lod_meshes.size(), tree_name + ": mismos LODs")
	for lod in fresh.lod_meshes.size():
		_check(_same_mesh(fresh.lod_meshes[lod], saved.lod_meshes[lod]), "%s: LOD%d idéntico" % [tree_name, lod])
	var a: CylinderShape3D = fresh.collision_shapes[0]
	var b: CylinderShape3D = saved.collision_shapes[0]
	_check(a.radius == b.radius and a.height == b.height and fresh.collision_shapes[1] == saved.collision_shapes[1],
		tree_name + ": misma colisión")
	var old_item := fresh.scene.instantiate() as Item
	var new_item := saved.scene.instantiate() as Item
	_check(new_item != null and new_item.item_data == old_item.item_data and new_item.health == old_item.health
		and new_item.get_child_count() == old_item.get_child_count(), tree_name + ": misma escena de tala")
	old_item.free()
	new_item.free()
	var perches := TreePerchBaker.bake(saved.mesh, saved.perch_points)
	_check(perches.perches == fresh.perch_data.perches and perches.bounds == fresh.perch_data.bounds,
		tree_name + ": mismos posaderos")
	var shared := planet._build_item_shared_data(0, {"scene": path})
	_check(shared.lod_meshes[0] == saved.mesh and shared.registered_scene is Item and not shared.perch_data.is_empty(),
		tree_name + ": el planeta usa el guardado")
	shared.registered_scene.free()
	var key := TreeCache.generator_key()
	TreeCache._generator_key = key + "otro"
	_check(TreeCache.fetch(path).is_empty(), tree_name + ": no vale si cambia el generador")
	TreeCache._generator_key = key
	planet.voxel_terrain.free()
	planet.free()


func _same_mesh(a: ArrayMesh, b: ArrayMesh) -> bool:
	if a.get_surface_count() != b.get_surface_count() or a.get_aabb() != b.get_aabb():
		return false
	for s in a.get_surface_count():
		if a.surface_get_format(s) != b.surface_get_format(s) or a.surface_get_arrays(s) != b.surface_get_arrays(s):
			return false
		var old := a.surface_get_material(s) as ShaderMaterial
		var new := b.surface_get_material(s) as ShaderMaterial
		if old == null and new == null:
			continue
		if old == null or new == null or old.shader != new.shader:
			return false
		for uniform in old.shader.get_shader_uniform_list():
			if old.get_shader_parameter(uniform.name) != new.get_shader_parameter(uniform.name):
				print("     distinto: ", uniform.name)
				return false
	return true


## El salto de test_water_current: una celda que cae y un remanso.
func _check_rivers() -> void:
	var size := Vector2i(512, 256)
	var bed := Image.create(size.x, size.y, false, Image.FORMAT_RF)
	var dist := Image.create(size.x, size.y, false, Image.FORMAT_R8)
	dist.fill(Color.WHITE)
	bed.fill(Color(160, 0, 0))
	var cells := PackedInt32Array()
	for y in range(126, 131):
		for x in range(254, 260):
			cells.append_array([y * size.x + x, 0])
			if x <= 256:
				bed.set_pixel(x, y, Color(176 if y == 129 else 180, 0, 0))
	var field := {"dist": dist, "bed": bed, "surface_cells": cells, "hydro_size": size, "cache_key": "prueba",
		"seg": PackedFloat32Array([254, 128, 260, 128, 180, 160, 8, 8]),
		"channel_depth": 3.5, "bank_height": 2.8, "carve_range": 190.0, "bank_width": 12.0}
	DirAccess.remove_absolute(RIVER_CACHE)
	var plain := _river(field, "")
	_check(not FileAccess.file_exists(RIVER_CACHE), "ríos: sin ruta no se guarda nada")
	var fresh := _river(field, RIVER_CACHE)
	_check(FileAccess.file_exists(RIVER_CACHE), "ríos: se guardan")
	var key := fresh._cache_key(field, SEA_RADIUS)
	_check(not RiverWater._load_cache(RIVER_CACHE, key).is_empty(), "ríos: se leen con su clave")
	var saved := _river(field, RIVER_CACHE)
	print("     %d celdas de rociones y %d pies" % [plain._spray_cells.size(), _feet(plain).size()])
	for other: RiverWater in [fresh, saved]:
		var label := "ríos (%s): " % ("recién hechos" if other == fresh else "guardados")
		_check(plain.get_child_count() > 0 and plain.get_child_count() == other.get_child_count(), label + "mismas mallas")
		var same := true
		for i in plain.get_child_count():
			var a: MeshInstance3D = plain.get_child(i)
			var b: MeshInstance3D = other.get_child(i)
			same = same and a.position == b.position and a.mesh.surface_get_arrays(0) == b.mesh.surface_get_arrays(0) \
				and a.get_instance_shader_parameter(&"river_bank_fade") == b.get_instance_shader_parameter(&"river_bank_fade")
		_check(same, label + "vértices y orilla idénticos")
		_check(not plain._spray_cells.is_empty() and plain._spray_cells == other._spray_cells
			and plain._spray_data == other._spray_data and plain._grid_size == other._grid_size, label + "mismos rociones")
		_check(_feet(plain) == _feet(other) and not _feet(plain).is_empty(), label + "mismos pies de salto")
		_check(_faces(plain) == _faces(other), label + "mismas caras de detalle")
	field.cache_key = "otros ríos"
	_check(RiverWater._load_cache(RIVER_CACHE, fresh._cache_key(field, SEA_RADIUS)).is_empty(),
		"ríos: no valen si cambian los ríos")
	for water: RiverWater in [plain, fresh, saved]:
		water.free()
	DirAccess.remove_absolute(RIVER_CACHE)


func _river(field: Dictionary, path: String) -> RiverWater:
	var water := RiverWater.new()
	water.build(field, SEA_RADIUS, SEA_RADIUS, path)
	return water


func _feet(water: RiverWater) -> Dictionary:
	var out := {}
	for tile in water._detail._feet:
		out[tile] = water._detail._feet[tile].map(RiverWater._pack_foot)
	return out


func _faces(water: RiverWater) -> Array:
	var out := []
	for tile in water._detail._tiles:
		for part: MeshInstance3D in water._detail._tiles[tile]:
			out.append([tile, part.get_index(), water._detail._tiles[tile][part], water._detail._sources[part][2]])
	return out
