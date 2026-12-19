extends Node

var _failures: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_ratio_assignment()
	var config := JSON.new()
	config.parse(FileAccess.get_file_as_string("res://data/planet/planet_earth.json"))
	var vegetation: Dictionary = config.data.vegetation_settings
	var planet := Planet.new(VoxelLodTerrain.new())
	planet.radius = 30000.0
	# Con el clima real: la hierba de la jungla solo se registra si hay regiones.
	planet.climate = ClimateField.new(config.data.climate_settings, planet.radius)
	var items: int = 0
	var cfg: Dictionary = {}
	var bands_by_scene := {}
	# Cargar todas las bandas con independencia del perfil gráfico local.
	var distance_setting = SettingsManager.value("graphics/grass_distance")
	Settings.set_value("graphics/grass_distance", 2)
	for item in vegetation.items:
		if not item.has("grass_lods"):
			continue
		cfg = item.grass_lods
		var first_id: int = planet._next_library_id
		# Sin generar el mundo ni hornear texturas: comprobar el registro real de items.
		await planet._load_vegetation_item(items, item, vegetation.generators, [])
		if not bands_by_scene.has(item.scene):
			bands_by_scene[item.scene] = {}
		for id in range(first_id, planet._next_library_id):
			var band = planet.voxel_instancer.library.get_item(id)
			bands_by_scene[item.scene][band.lod_index] = id
		items += 1
	await _check_generator_cache(vegetation)
	Settings.set_value("graphics/grass_distance", distance_setting)
	_check(bands_by_scene.size() == 5, "Cinco variantes de hierba (con la alta de la jungla)")
	_check(planet._next_library_id == 15, "Registradas las 15 bandas")
	_check(planet.item_transparent_materials.size() == 15, "Cada banda recibe luz y viento")
	var morph_end: Array = cfg.lod_morph_end_m
	for id in planet._next_library_id:
		var item = planet.voxel_instancer.library.get_item(id)
		var material: ShaderMaterial = null
		for lod in 4:
			_check(item.get_mesh(lod) != null, "LOD geométrico registrado")
			if item.get_mesh(lod).get_surface_count() > 0:
				if material == null:
					material = item.get_mesh(lod).surface_get_material(0)
				_check(item.get_mesh(lod).surface_get_material(0) == material, "Material compartido dentro de la banda")
		_check(material.shader.resource_path.ends_with("grass_wind.gdshader"), "Todas las bandas usan el shader del modelo")
		_check(material.get_shader_parameter("lod_morph_enabled") == true, "Morph de LOD activo")
		_check(item.scene == null, "No se crean nodos ni colisiones por mata")
		_check(item.cast_shadow == RenderingServer.SHADOW_CASTING_SETTING_OFF, "Sombras desactivadas como en LOD0")
		_check(item.hide_beyond_max_lod, "Los bloques más allá del relevo no se dibujan")
		var end: float = material.get_shader_parameter("fade_end")
		_check(end <= planet._get_lod_view_distance(item.lod_index), "Desaparición antes del límite del terreno")
		if item.lod_index >= 1:
			_check(material.get_shader_parameter("fade_in_end") > 0.0, "La banda se oculta cerca: no repite la anterior")
		if item.lod_index >= 2:
			_check(item.generator.emit_mode == VoxelInstanceGenerator.EMIT_FROM_FACES, "Generación por superficie")
		_check_band_slots(planet, item, material, morph_end)
	# Relevos encadenados: cada banda entra exactamente mientras sale la anterior.
	var pairs: Array = []
	for bands in bands_by_scene.values():
		var complete: bool = bands.has(0) and bands.has(1) and bands.has(2)
		_check(complete, "Bandas 0, 1 y 2 por variante")
		if complete:
			pairs.append_array([[bands[0], bands[1]], [bands[1], bands[2]]])
	for pair in pairs:
		var out_mat: ShaderMaterial = _band_material(planet, pair[0])
		var in_mat: ShaderMaterial = _band_material(planet, pair[1])
		_check(is_equal_approx(out_mat.get_shader_parameter("fade_start"), in_mat.get_shader_parameter("fade_in_start")), "Relevo sin hueco al empezar")
		_check(is_equal_approx(out_mat.get_shader_parameter("fade_end"), in_mat.get_shader_parameter("fade_in_end")), "Relevo sin hueco al terminar")
	planet.voxel_instancer.free()
	planet.voxel_terrain.free()
	planet.free()
	await get_tree().process_frame
	print("GRASS INSTANCER TESTS: %d failures" % _failures)
	get_tree().quit(1 if _failures else 0)


func _check_generator_cache(vegetation: Dictionary) -> void:
	var cache := {}
	var planet := Planet.new(VoxelLodTerrain.new())
	planet.radius = 30000.0
	var entry: Dictionary = vegetation.items.filter(func(i): return i.has("grass_lods"))[0].duplicate(true)
	entry.lod_index = [0, 1]
	entry.generator = [entry.generator[0]]
	var lib := planet.voxel_instancer.library
	for i in 2:
		await planet._load_vegetation_item(i, entry, vegetation.generators, [], cache)
	var first := lib.get_item(0).generator
	_check(first == lib.get_item(2).generator, "Las variantes comparten el generador de la misma banda")
	_check(first != lib.get_item(1).generator, "Cada banda conserva su generador")
	var scale_before := first.max_scale
	entry.height_m = [1.0, 2.0]
	await planet._load_vegetation_item(2, entry, vegetation.generators, [], cache)
	_check(first != lib.get_item(4).generator and first.max_scale == scale_before,
		"Las alturas por malla no cambian la escala de otras variantes")
	planet.voxel_terrain.free()
	planet.free()


## El módulo recorta cada ratio con los valores que tiene en ese momento: asignados en
## orden, los de la hierba cercana acababan en los de por defecto desplazados.
func _test_ratio_assignment() -> void:
	var planet := Planet.new(VoxelLodTerrain.new())
	for ratios in [[0.8, 0.9, 0.95, 1.2], [0.02, 0.05, 0.1, 1.0], [0.4, 0.45, 0.5, 0.55]]:
		var item := VoxelInstanceLibraryMultiMeshItem.new()
		planet._set_mesh_lod_ratios(item, ratios)
		for k in 4:
			_check(is_equal_approx(item.get("mesh_lod%d_distance_ratio" % k), ratios[k]),
				"Ratio %d aplicado tal cual en %s" % [k, str(ratios)])
	planet.voxel_instancer.free()
	planet.voxel_terrain.free()
	planet.free()


## Sin saltos: un bloque solo pasa a una malla más simple cuando todas sus matas,
## hasta la esquina más lejana del bloque, han terminado el morph hacia ella. La
## malla vacía solo cubre bloques cuyas matas están todas dentro del relevo de entrada.
func _check_band_slots(planet: Planet, item, material: ShaderMaterial, morph_end: Array) -> void:
	var view: float = planet._get_lod_view_distance(item.lod_index)
	var reach: float = float(planet._instancer_block_size(item.lod_index)) * 0.866
	var previous_ratio: float = 0.0
	for slot in 4:
		var ratio: float = item.get("mesh_lod%d_distance_ratio" % slot)
		_check(ratio > previous_ratio, "Ratios de malla estrictamente crecientes")
		previous_ratio = ratio
		var mesh: Mesh = item.get_mesh(slot)
		if mesh.get_surface_count() == 0:
			_check(ratio * view + reach <= float(material.get_shader_parameter("fade_in_start")) + 0.01,
				"La malla vacía solo cubre bloques ocultos")
			continue
		if slot == 3:
			continue
		var next: Mesh = item.get_mesh(slot + 1)
		var this_lod: int = _mesh_lod(mesh)
		var next_lod: int = _mesh_lod(next)
		_check(next_lod >= this_lod, "Las mallas no ganan detalle con la distancia")
		if next_lod > this_lod:
			_check(ratio * view >= float(morph_end[next_lod - 1]) + reach - 0.01,
				"Banda %d: el bloque cambia a LOD%d con el morph terminado" % [item.lod_index, next_lod])


func _mesh_lod(mesh: Mesh) -> int:
	var custom: PackedFloat32Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0]
	return int(custom[3]) >> 2


func _band_material(planet: Planet, id: int) -> ShaderMaterial:
	var item = planet.voxel_instancer.library.get_item(id)
	for lod in 4:
		if item.get_mesh(lod).get_surface_count() > 0:
			return item.get_mesh(lod).surface_get_material(0)
	return null


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)
