extends Node

## Árboles Branching: mallas por LOD, datos por vértice para viento/sombras/luz, atlas de
## impostor y registro en tres bandas del instancer.
##   godot --headless --path . res://tests/vegetation/test_trees.tscn

## Presupuesto de triángulos por LOD (el pino, la especie más cargada, ronda 10,4k en LOD0).
const Presets = preload("res://tools/vegetation/tree_presets.gd")
const MAX_TRIANGLES := [11000, 4000, 1400, 500]

var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var config := JSON.new()
	config.parse(FileAccess.get_file_as_string("res://data/planet/planet_earth.json"))
	var vegetation: Dictionary = config.data.vegetation_settings
	var tree_items: Array = []
	for item in vegetation.items:
		if item.has("tree_lods"):
			tree_items.append(item)
	# Nueve templados (pinos, olivos, manzanos, almendros) y siete del bioma nevado (tres piceas, un
	# pino y dos abedules en la taiga, y la picea enana de la línea de árboles), más un abedul de
	# ribera, cuatro palmeras y ocho entradas para la jungla (dos palmeras de orilla, dos caobas
	# del dosel, dos ceibas emergentes y dos yarumos).
	_check(tree_items.size() == 29, "Veintinueve entradas de árboles con LOD")

	for item in tree_items:
		var scene_name: String = str(item.scene).get_file().get_basename()
		var root: Node = load(item.scene).instantiate()
		var tree: Tree3D = null
		for child in root.get_children():
			if child is Tree3D:
				tree = child
		var palm: bool = tree != null and tree.shape == Tree3D.SHAPE_PALM
		_check(tree != null and (palm or tree.shape == Tree3D.SHAPE_BRANCHING), scene_name + ": forma Branching o palmera")
		if tree == null:
			root.free()
			continue
		var lods: Array = TreeCrownShading.bake_lods(tree, scene_name)
		_check_lods(scene_name, lods, palm)
		_check(TreeOctaImpostor.has_atlases(scene_name), scene_name + ": atlas de impostor horneados")
		if TreeOctaImpostor.has_atlases(scene_name):
			var atlas: Texture2D = load(TreeOctaImpostor.atlas_paths(scene_name)[0])
			_check(atlas.get_width() == TreeOctaImpostor.FRAMES * TreeOctaImpostor.FRAME_PX,
				scene_name + ": atlas de %d vistas de %d px" % [TreeOctaImpostor.FRAMES, TreeOctaImpostor.FRAME_PX])
		if not palm and Presets.is_deciduous(scene_name):
			_check_seasons(scene_name, tree)
		elif not palm:
			_check_evergreen(scene_name, tree)
		_check(tree.get_collision_height() >= 1.0 and tree.get_collision_radius() > 0.05,
			scene_name + ": cilindro de colisión del tronco")
		root.free()

	await _check_registration(tree_items, vegetation.generators, vegetation.hemisphere_graph_function)
	print("TREE TESTS: %d failures" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


## Los perennes de la jungla (ceiba, caoba y yarumo) no cambian con las estaciones ni llevan atlas sin hoja.
func _check_evergreen(scene_name: String, tree: Tree3D) -> void:
	var foliage := tree.twig_materials[0] as ShaderMaterial
	var bark := tree.material_trunk as ShaderMaterial
	_check(foliage != null and foliage.get_shader_parameter("deciduous") != true, scene_name + ": follaje perenne")
	_check(bark != null and bark.get_shader_parameter("deciduous") != true, scene_name + ": corteza de perenne")
	_check(not TreeOctaImpostor.has_atlases(scene_name, true), scene_name + ": sin atlas de invierno")


## Los árboles Branching caducos (todos salvo los de la jungla): follaje y corteza marcados y atlas sin hoja del
## impostor (con mipmaps, como el normal: sin ellos el bosque lejano parpadea en invierno).
func _check_seasons(scene_name: String, tree: Tree3D) -> void:
	var foliage := tree.twig_materials[0] as ShaderMaterial
	var bark := tree.material_trunk as ShaderMaterial
	_check(foliage != null and foliage.get_shader_parameter("deciduous") == true, scene_name + ": follaje caduco")
	_check(bark != null and bark.get_shader_parameter("deciduous") == true, scene_name + ": corteza de caduco")
	_check(TreeOctaImpostor.has_atlases(scene_name, true), scene_name + ": atlas de impostor sin hoja")
	if TreeOctaImpostor.has_atlases(scene_name, true):
		for path in TreeOctaImpostor.atlas_paths(scene_name, true):
			var atlas: Texture2D = load(path)
			var import_settings := FileAccess.get_file_as_string(path + ".import")
			_check(atlas.get_width() == TreeOctaImpostor.FRAMES * TreeOctaImpostor.FRAME_PX
				and "mipmaps/generate=true" in import_settings and "compress/mode=2" in import_settings,
				path.get_file() + ": tamaño, mipmaps y compresión VRAM")


func _check_lods(scene_name: String, lods: Array, palm: bool = false) -> void:
	_check(lods.size() == 4, scene_name + ": cuatro LODs")
	var size0: Vector3 = lods[0].get_aabb().size
	var previous := 1 << 30
	for lod in lods.size():
		var mesh: Mesh = lods[lod]
		var tris := 0
		for s in mesh.get_surface_count():
			tris += mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX].size() / 3
		_check(tris <= MAX_TRIANGLES[lod], "%s: LOD%d con %d triángulos (máx %d)" % [scene_name, lod, tris, MAX_TRIANGLES[lod]])
		_check(tris < previous, "%s: LOD%d más ligero que el anterior" % [scene_name, lod])
		previous = tris
		# Misma silueta en los LODs que se dibujan: el esqueleto es el mismo. El LOD3 geométrico
		# no se usa con relevo de bandas (lejos va el impostor) y agranda mucho sus tarjetas.
		var size: Vector3 = mesh.get_aabb().size
		_check(lod == 3 or absf(size.y - size0.y) / size0.y < 0.15 and absf(size.x - size0.x) / size0.x < 0.3,
			"%s: LOD%d conserva el tamaño del LOD0" % [scene_name, lod])
	_check_vertex_data(scene_name, lods[0], palm)
	_check_morph(scene_name, lods, palm)


## Relevo sin tramado: cada LOD lleva dónde acaba cada vértice en el siguiente, y al final del tramo
## las dos mallas son la misma (cada tarjeta del LOD que entra tiene la suya).
func _check_morph(scene_name: String, lods: Array, palm: bool) -> void:
	var foliage: ShaderMaterial = lods[0].surface_get_material(1)
	_check((foliage.get_shader_parameter("lod_morph") == true) != palm, scene_name + ": relevo de la hoja por transformación")
	if palm:
		return
	for lod in 2:
		var arrays: Array = lods[lod].surface_get_arrays(1)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var offsets: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
		var pending := {}
		for vertex in lods[lod + 1].surface_get_arrays(1)[Mesh.ARRAY_VERTEX]:
			var key := Vector3i((vertex * 200.0).round())
			pending[key] = pending.get(key, 0) + 1
		var kept := 0
		var lost := 0
		for k in verts.size():
			if offsets[k * 4 + 3] >= 0.0:
				continue
			kept += 1
			var target := verts[k] + Vector3(offsets[k * 4], offsets[k * 4 + 1], offsets[k * 4 + 2])
			if not pending.has(Vector3i((target * 200.0).round())):
				lost += 1
		var next_size: int = lods[lod + 1].surface_get_array_len(1)
		# Alguna coordenada puede caer justo en el redondeo de la rejilla de 5 mm.
		_check(kept == next_size and lost <= next_size / 50,
			"%s: el LOD%d acaba siendo el LOD%d (%d de %d vértices, %d fuera)" % [scene_name, lod, lod + 1, kept, next_size, lost])


func _check_vertex_data(scene_name: String, mesh: Mesh, palm: bool = false) -> void:
	_check(mesh.get_surface_count() >= 2, scene_name + ": madera y follaje en superficies separadas")
	var wood := mesh.surface_get_arrays(0)
	var wood_colors: PackedColorArray = wood[Mesh.ARRAY_COLOR]
	var wood_uv2: PackedVector2Array = wood[Mesh.ARRAY_TEX_UV2]
	_check(not wood_colors.is_empty() and not wood_uv2.is_empty(), scene_name + ": madera con COLOR y UV2")
	var wood_ok := true
	for c in wood_colors:
		wood_ok = wood_ok and is_equal_approx(c.a, 1.0) and c.r > 0.0 and c.r <= 1.0
	_check(wood_ok, scene_name + ": madera marcada (COLOR.a = 1) con oclusión en (0, 1]")
	_check(not wood[Mesh.ARRAY_TANGENT].is_empty(), scene_name + ": madera con tangentes para el normal map")

	var leaves := mesh.surface_get_arrays(1)
	var verts: PackedVector3Array = leaves[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = leaves[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = leaves[Mesh.ARRAY_COLOR]
	var uv2: PackedVector2Array = leaves[Mesh.ARRAY_TEX_UV2]
	_check(colors.size() == verts.size() and uv2.size() == verts.size(), scene_name + ": tarjetas con COLOR y UV2")
	var center := Vector3.ZERO
	for v in verts:
		center += v
	center /= maxf(verts.size(), 1)
	var outward := 0
	var cards_ok := true
	var finite := true
	for k in verts.size():
		if normals[k].dot(verts[k] - center) > 0.0:
			outward += 1
		cards_ok = cards_ok and colors[k].a < 0.95 and colors[k].b >= 0.0 and colors[k].b <= 1.0 \
			and uv2[k].y >= 0.0 and uv2[k].y <= 1.0
		finite = finite and normals[k].is_finite() and is_equal_approx(normals[k].length(), 1.0)
	_check(cards_ok, scene_name + ": tarjetas con aleatorio < 0,9 en COLOR.a y pesos de viento en [0, 1]")
	_check(finite, scene_name + ": normales de tarjeta finitas y unitarias")
	# Desde el centro de las tarjetas. El de las frondas queda dentro del penacho, por encima de
	# las que cuelgan: en la palmera ronda el 80-86 %.
	var outward_min := 0.75 if palm else 0.85
	_check(outward > verts.size() * outward_min, scene_name + ": normales de copa hacia fuera (%d %%)" % (100 * outward / maxi(verts.size(), 1)))


func _check_registration(tree_items: Array, generators: Array, graphs: Array) -> void:
	var terrain := VoxelLodTerrain.new()
	terrain.streaming_system = VoxelLodTerrain.STREAMING_SYSTEM_CLIPBOX
	terrain.mesh_block_size = 32
	terrain.secondary_lod_distance = 28.0
	var planet := Planet.new(terrain)
	planet.radius = 30000.0
	var item: Dictionary = tree_items[0].duplicate(true)
	item.generator = [item.generator[0]]
	await planet.vegetation.load_item(0, item, generators, graphs)
	# Item principal (banda 4: impostor, cuerpos y detalle, mismas posiciones cerca y lejos) e
	# items de impostores lejanos (bandas 5 y 6), registrados al final: no desplazan los ids.
	_check(planet.vegetation.next_library_id == 1, "Los impostores lejanos se registran después del resto")
	planet.vegetation.forest.register_far_items()
	_check(planet.vegetation.next_library_id == 3, "Un árbol: item principal y dos de impostores lejanos")
	if planet.vegetation.next_library_id != 3:
		return
	var far_id := 1
	var band = planet.voxel_instancer.library.get_item(0)
	_check(band.lod_index == 4, "Banda lejana 4")
	var far = planet.voxel_instancer.library.get_item(far_id)
	_check(far.lod_index == 5 and far.collision_shapes.is_empty() and not planet.vegetation.item_packed_scenes.has(far_id),
		"Impostores lejanos en la banda 5, sin cuerpos ni tala")
	var near_out := Vector2(band.get_mesh(0).surface_get_material(0).get_shader_parameter("fade_out_start"),
		band.get_mesh(0).surface_get_material(0).get_shader_parameter("fade_out_end"))
	var far_in := Vector2(far.get_mesh(0).surface_get_material(0).get_shader_parameter("fade_in_start"),
		far.get_mesh(0).surface_get_material(0).get_shader_parameter("fade_in_end"))
	_check(near_out.y > near_out.x and near_out.is_equal_approx(far_in), "Los impostores lejanos entran donde salen los de la banda 4")
	var farther = planet.voxel_instancer.library.get_item(far_id + 1)
	if band.generator.has_method("set_precompiled_noise_graph"):
		_check(band.generator.noise_graph != null and band.generator.noise_graph == far.generator.noise_graph
			and band.generator.noise_graph == farther.generator.noise_graph,
			"Las tres bandas reutilizan el grafo de densidad compilado")
		_check(band.generator != far.generator and far.generator != farther.generator
			and band.generator != farther.generator, "Los ajustes del generador siguen separados por banda")
		_check(far.generator.noise == null and far.generator.noise_threshold == 0.0,
			"El parcheo del pino solo se aplica dentro del grafo")
	_check(is_equal_approx(near_out.y, 768.0 - 256.0 * sqrt(3.0)), "Relevo de la banda 4 a 325 m")
	_check(band.get_mesh(0).surface_get_array_len(0) == 4 and band.get_mesh(0).surface_get_array_index_len(0) == 6,
		"El impostor comparte las cuatro esquinas del quad")
	var last_spread: float = TreeDetailRenderer.LOD_SPREAD[2]
	for other in [band, far, farther]:
		var mat: ShaderMaterial = other.get_mesh(0).surface_get_material(0)
		_check(is_equal_approx(mat.get_shader_parameter("fade_in_spread"), last_spread),
			"La banda %d recibe el desplazamiento del relevo anterior" % other.lod_index)
		last_spread = mat.get_shader_parameter("fade_out_spread")
		_check(last_spread > 0.0, "La banda %d escalona su salida por árbol" % other.lod_index)
		var required: float = mat.get_shader_parameter("fade_out_end") + last_spread
		var scale: int = 1 << other.lod_index
		var distance := terrain.lod_distance + terrain.secondary_lod_distance * scale
		if "mesh_lod_range_from_bounds" in other:
			distance = other.get("mesh_lod_range_from_bounds")
		else:
			required += terrain.mesh_block_size * scale * sqrt(3.0) * 0.5
		_check(other.hide_beyond_max_lod and distance * other.mesh_lod3_distance_ratio >= required,
			"La banda %d cubre hasta la última esquina del bloque durante el fundido" % other.lod_index)
	var far_material: ShaderMaterial = far.get_mesh(0).surface_get_material(0)
	var shadow_end = far_material.get_shader_parameter("shadow_fade_out_end")
	var shadows := RenderingServer.SHADOW_CASTING_SETTING_OFF
	if shadow_end != null and shadow_end > 0.0:
		shadows = band.cast_shadow
		var shadow_start: float = far_material.get_shader_parameter("shadow_fade_out_start")
		_check(shadow_end > shadow_start and shadow_start >= far_in.y, "La sombra se apaga después del relevo")
	_check(far.cast_shadow == shadows and farther.cast_shadow == RenderingServer.SHADOW_CASTING_SETTING_OFF,
		"Solo la banda con fundido de sombra puede prolongar la sombra de la banda 4")
	if ClassDB.class_has_integer_constant("VoxelInstanceGenerator", "EMIT_FROM_SURFACE_LATTICE"):
		for other in [band, far, farther]:
			var step: float = 2.0 * other.generator.snap_to_generator_sdf_search_distance \
				/ (other.generator.snap_to_generator_sdf_sample_count - 1)
			_check(is_equal_approx(step, ForestBands.SDF_STEP), "Las bandas muestrean los mismos radios del SDF")
			_check(other.generator.lattice_seed == band.generator.lattice_seed
				and other.generator.density == band.generator.density
				and other.generator.max_slope_degrees == band.generator.max_slope_degrees
				and other.generator.snap_to_generator_sdf_enabled,
				"Las bandas comparten rejilla y filtro de pendiente sobre el SDF")
	var far_out := Vector2(far.get_mesh(0).surface_get_material(0).get_shader_parameter("fade_out_start"),
		far.get_mesh(0).surface_get_material(0).get_shader_parameter("fade_out_end"))
	var farther_in := Vector2(farther.get_mesh(0).surface_get_material(0).get_shader_parameter("fade_in_start"),
		farther.get_mesh(0).surface_get_material(0).get_shader_parameter("fade_in_end"))
	_check(farther.lod_index == 6 and far_out.is_equal_approx(farther_in) and far_out.x > near_out.y,
		"La banda 6 entra donde sale la 5")
	_check(farther.generator.snap_to_generator_sdf_search_distance > band.generator.snap_to_generator_sdf_search_distance,
		"La búsqueda del SDF crece con la banda")
	_check(band.generator.snap_to_generator_sdf_enabled,
		"Las instancias se ajustan al SDF del generador (la malla de LOD 4 se separa del suelo)")
	_check(not band.collision_shapes.is_empty() and planet.vegetation.item_packed_scenes.has(0),
		"Colisión y tala en el item del árbol")
	_check(band.collision_distance >= planet.vegetation.tree_detail_renderer._lod_ranges[-1],
		"La colisión (cuerpos) cubre el último fundido del detalle")
	var mesh_height: float = planet.vegetation.tree_detail_renderer.lod_meshes(0)[0].get_aabb().end.y
	var heights: Array = item.height_m
	_check(is_equal_approx(band.generator.min_scale * mesh_height, float(heights[0]))
		and is_equal_approx(band.generator.max_scale * mesh_height, float(heights[1])), "height_m fija la altura real")
	var impostor_material: ShaderMaterial = band.get_mesh(0).surface_get_material(0)
	_check(impostor_material.shader.resource_path.ends_with("tree_octa_impostor.gdshader"), "El item dibuja el impostor octaédrico")
	var clusters := impostor_material.get_shader_parameter("leaf_clusters") as Texture2D
	_check(clusters != null and clusters.get_image().has_mipmaps(),
		"Las pinceladas del impostor se filtran con la distancia")
	for distant in [far, farther]:
		var material: ShaderMaterial = distant.get_mesh(0).surface_get_material(0)
		_check(material.get_shader_parameter("leaf_clusters") == clusters,
			"Las bandas de impostores comparten la textura de pinceladas")
	var renderer: TreeDetailRenderer = planet.vegetation.tree_detail_renderer
	_check(renderer != null and renderer.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF,
		"El detalle no se interpola: al rehacer una celda cada índice pasa a ser otro árbol")
	var detail: Array = renderer.lod_meshes(0) if renderer != null else []
	_check(detail.size() == 3, "Detalle registrado: tres LODs de geometría")
	if detail.size() != 3:
		return
	# Fundidos encadenados sobre el mismo árbol: cada LOD entra donde sale el anterior y el
	# impostor donde sale el LOD2.
	var previous_out := Vector2.ZERO
	var previous_spread := 0.0
	for lod in 3:
		var material: ShaderMaterial = detail[lod].surface_get_material(1)
		var fade_in := Vector2(material.get_shader_parameter("fade_in_start") if lod > 0 else 0.0,
			material.get_shader_parameter("fade_in_end") if lod > 0 else 0.0)
		var fade_out := Vector2(material.get_shader_parameter("fade_out_start"), material.get_shader_parameter("fade_out_end"))
		_check(lod == 0 or fade_in.is_equal_approx(previous_out), "LOD%d entra donde sale el LOD%d" % [lod, lod - 1])
		var spread: float = material.get_shader_parameter("fade_out_spread")
		var bark: ShaderMaterial = detail[lod].surface_get_material(0)
		_check(spread > 0.0 and is_equal_approx(spread, bark.get_shader_parameter("fade_out_spread")),
			"Tronco y hojas del LOD%d salen juntos" % lod)
		_check(lod == 0 or (is_equal_approx(material.get_shader_parameter("fade_in_spread"), previous_spread)
			and is_equal_approx(bark.get_shader_parameter("fade_in_spread"), previous_spread)),
			"LOD%d entra con el mismo desplazamiento que el anterior" % lod)
		# Ambos tramos se desplazan con la misma fase. Comprobar la separación mínima
		# para un mismo árbol en los dos extremos (-1 y +1).
		_check(fade_out.x - fade_in.y > absf(spread - previous_spread) and fade_out.y > fade_out.x,
			"LOD%d tiene un fundido progresivo sin solaparse con el siguiente relevo" % lod)
		_check(renderer._lod_ranges[2 * lod] <= maxf(0.0, fade_in.x - previous_spread - TreeDetailRenderer.MARGIN)
			and renderer._lod_ranges[2 * lod + 1] >= fade_out.y + spread + TreeDetailRenderer.MARGIN,
			"Las celdas del LOD%d cubren el fundido completo con margen para el vuelo" % lod)
		_check(material.get_shader_parameter("lod_morph_in") == (lod > 0) and material.get_shader_parameter("lod_morph_out") == (lod < 2),
			"LOD%d: la hoja se transforma entre LODs y se funde con el impostor" % lod)
		previous_out = fade_out
		previous_spread = spread
	var imp_in := Vector2(impostor_material.get_shader_parameter("fade_in_start"), impostor_material.get_shader_parameter("fade_in_end"))
	_check(imp_in.is_equal_approx(previous_out)
		and is_equal_approx(previous_spread, impostor_material.get_shader_parameter("fade_in_spread")), "El impostor entra donde sale el LOD2")
	# La sombra del impostor entra donde sale la del último LOD que proyecta (los siguientes no
	# proyectan): ni hueco ni doble sombra en el relevo.
	var last_shadow: ShaderMaterial = detail[TreeDetailRenderer.SHADOW_LODS - 1].surface_get_material(1)
	_check(is_equal_approx(impostor_material.get_shader_parameter("shadow_fade_in_spread"),
		last_shadow.get_shader_parameter("fade_out_spread")), "La sombra del impostor respeta el desplazamiento del árbol")
	var imp_shadow_in := Vector2(impostor_material.get_shader_parameter("shadow_fade_in_start"),
		impostor_material.get_shader_parameter("shadow_fade_in_end"))
	_check(imp_shadow_in.is_equal_approx(Vector2(last_shadow.get_shader_parameter("fade_out_start"),
		last_shadow.get_shader_parameter("fade_out_end"))), "La sombra del impostor entra donde sale la del LOD%d" % (TreeDetailRenderer.SHADOW_LODS - 1))
	var registered := 0
	for entry in planet.materials.vegetation:
		if entry.shader == impostor_material or entry.shader == detail[0].surface_get_material(1):
			registered += 1
	_check(registered == 2, "Impostor y detalle reciben sol, planeta y viento")
	_check_cell_reuse(renderer)
	for scene in planet.vegetation.item_scenes.values():
		if is_instance_valid(scene):
			scene.free()
	planet.free()
	terrain.free()


func _check_cell_reuse(renderer: TreeDetailRenderer) -> void:
	var transforms := PackedFloat32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0])
	var slot := Vector4i.ZERO
	renderer._set_cell(0, slot, transforms)
	var cells: Dictionary = renderer._items[0].cells
	var first: MultiMeshInstance3D = cells[slot]
	for i in range(1, 101):
		renderer._set_cell(0, slot, PackedFloat32Array())
		slot.x = i
		transforms[3] = i * TreeDetailRenderer.CELL_SIZE
		renderer._set_cell(0, slot, transforms)
	_check(cells.size() == 1 and cells[slot] == first and first.visible and first.multimesh.instance_count == 1,
		"El detalle reutiliza una celda al recorrer cien posiciones")
	renderer._uploads = [[0, slot, PackedFloat32Array()], [0, Vector4i(0, 0, 0, 2), transforms]]
	renderer._flush_uploads(0)
	_check(cells.is_empty() and not first.visible and first.multimesh.instance_count == 0,
		"Una celda retirada deja de dibujar incluso a mitad de una subida")
	renderer._flush_uploads(-1)
	var far: MultiMeshInstance3D = cells[Vector4i(0, 0, 0, 2)]
	_check(renderer._uploads.is_empty() and far != first and far.multimesh.mesh == renderer.lod_meshes(0)[2]
		and far.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"El LOD2 conserva malla y sombras propias al reanudar la subida")


func _check(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		print("FAIL: ", label)
