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
	_check_meadow(planet, vegetation)
	_check_wind(planet)
	var items: int = 0
	var cfg: Dictionary = {}
	var bands_by_scene := {}
	# Cargar todas las bandas con independencia del perfil gráfico local.
	var distance_setting = SettingsManager.value("graphics/grass_distance")
	Settings.set_value("graphics/grass_distance", 2)
	for item in vegetation.items:
		if not item.has("grass_lods"):
			continue
		if not item.grass_lods.has("patch_mesh"):
			cfg = item.grass_lods
		var first_id: int = planet.vegetation.next_library_id
		# Sin generar el mundo ni hornear texturas: comprobar el registro real de items.
		await planet.vegetation.load_item(items, item, vegetation.generators, [])
		if not bands_by_scene.has(item.scene):
			bands_by_scene[item.scene] = {}
		for id in range(first_id, planet.vegetation.next_library_id):
			var band = planet.voxel_instancer.library.get_item(id)
			bands_by_scene[item.scene][band.lod_index] = id
		items += 1
	_check_contact(planet)
	await _check_generator_cache(vegetation)
	await _check_profiles(config.data)
	Settings.set_value("graphics/grass_distance", distance_setting)
	_check(bands_by_scene.size() == 5, "Cinco variantes de hierba (con la alta de la jungla)")
	_check(planet.vegetation.next_library_id == 20, "Registradas las 20 bandas")
	_check(planet.materials.vegetation.size() == 20, "Cada banda recibe luz y viento")
	var morph_end: Array = cfg.lod_morph_end_m
	var field: ImageTexture3D
	var atlas: Texture2DArray
	for id in planet.vegetation.next_library_id:
		var item = planet.voxel_instancer.library.get_item(id)
		var material: ShaderMaterial = null
		for lod in 4:
			_check(item.get_mesh(lod) != null, "Malla registrada")
			if item.get_mesh(lod).get_surface_count() > 0:
				if material == null:
					material = item.get_mesh(lod).surface_get_material(0)
				_check(item.get_mesh(lod).surface_get_material(0) == material, "Material compartido dentro de la banda")
		if item.lod_index >= 2:
			_check(material.shader.resource_path.ends_with("grass_patch_impostor.gdshader"), "Tarjeta lejana")
			if atlas == null:
				atlas = material.get_shader_parameter("patch_atlas")
			_check(atlas != null and atlas.get_layers() == 2 and atlas.get_width() == 256
				and material.get_shader_parameter("patch_atlas") == atlas, "Atlas lateral y cenital compartido")
			_check(item.get_mesh(0).get_faces().size() == 18, "Dos planos verticales y uno horizontal")
			_check(item.get_mesh(0) == item.get_mesh(3), "La tarjeta no cambia al cruzar bloques")
			if "mesh_lod_range_from_bounds" in item:
				_check(item.mesh_lod_range_from_bounds > material.get_shader_parameter("fade_end"),
					"El bloque conserva las tarjetas durante el fundido")
		else:
			_check(material.shader.resource_path.ends_with("grass_wind.gdshader"), "Geometría cercana")
			_check(material.get_shader_parameter("lod_morph_enabled") == true, "Morph de LOD activo")
			_check_band_slots(planet, item, material, morph_end)
		if field == null:
			field = material.get_shader_parameter("meadow_field")
		_check(material.get_shader_parameter("use_meadow_field") and field != null
			and material.get_shader_parameter("meadow_field") == field, "Mismo campo de viento en todas las bandas")
		_check(item.scene == null, "No se crean nodos ni colisiones por mata")
		_check(item.cast_shadow == RenderingServer.SHADOW_CASTING_SETTING_OFF, "Sombras desactivadas como en LOD0")
		_check(item.hide_beyond_max_lod, "Los bloques más allá del relevo no se dibujan")
		var end: float = material.get_shader_parameter("fade_end")
		_check(end <= planet.vegetation.lod_view_distance(item.lod_index), "Desaparición antes del límite del terreno")
		if item.lod_index >= 1:
			_check(material.get_shader_parameter("fade_in_end") > 0.0, "La banda se oculta cerca: no repite la anterior")
		if item.lod_index >= 2:
			_check(item.generator.emit_mode == VoxelInstanceGenerator.EMIT_FROM_FACES, "Generación por superficie")
	# Relevos encadenados: cada banda entra exactamente mientras sale la anterior.
	var pairs: Array = []
	for bands in bands_by_scene.values():
		var complete: bool = bands.has(0) and bands.has(1) and bands.has(2) and bands.has(3)
		_check(complete, "Bandas 0, 1, 2 y 3 por variante")
		if complete:
			pairs.append_array([[bands[0], bands[1]], [bands[1], bands[2]], [bands[2], bands[3]]])
			var near_mat := _band_material(planet, bands[1])
			var lib := planet.voxel_instancer.library
			for i in [2, 3]:
				var card_mat := _band_material(planet, bands[i])
				_check(card_mat.get_shader_parameter("tip_color") == near_mat.get_shader_parameter("tip_color"),
					"La tarjeta usa la paleta de su bioma")
			_check(is_equal_approx(lib.get_item(bands[3]).generator.density * 2.0,
				lib.get_item(bands[2]).generator.density), "Mitad de tarjetas en la última banda")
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


## Mismo orden que el planeta, que aplaza las tarjetas nuevas para conservar los ids.
func _check_profiles(config: Dictionary) -> void:
	var vegetation: Dictionary = config.vegetation_settings
	for level in [0, 1, 2]:
		Settings.set_value("graphics/grass_distance", level)
		var planet := Planet.new(VoxelLodTerrain.new())
		planet.radius = 30000.0
		planet.climate = ClimateField.new(config.climate_settings, planet.radius)
		var queue: Array[Callable] = []
		var cache := {}
		for item in vegetation.items:
			if item.has("grass_lods"):
				await planet.vegetation.load_item(0, item, vegetation.generators, [], cache, {}, queue.append)
		_check(planet.vegetation.next_library_id == [5, 10, 15][level], "Se conservan los ids anteriores")
		for register in queue:
			register.call()
		_check(planet.vegetation.next_library_id == [5, 15, 20][level], "Bandas según la distancia elegida")
		var reach := 0.0
		for id in planet.vegetation.next_library_id:
			reach = maxf(reach, _band_material(planet, id).get_shader_parameter("fade_end"))
		_check(reach == [40.0, 160.0, 320.0][level], "Distancia final del perfil %d" % level)
		planet.voxel_terrain.free()
		planet.free()


## Pradera costera a 38,7°: la máscara de bosque termina antes de que empiece la taiga.
## Sin el relieve horneado la superficie de prueba es la esfera de radio 30000.
func _check_meadow(planet: Planet, vegetation: Dictionary) -> void:
	var surface := planet.radius + 3.0
	var meadow := Vector3(-3482, 18738, -23146).normalized() * surface
	var graphs: Array = vegetation.hemisphere_graph_function
	for name in ["grass_generator_green", "grass_far_generator_green", "tree_generator_green"]:
		var cfg: Dictionary = vegetation.generators.filter(func(g): return g.name == name)[0]
		var generator := planet.vegetation.generators.build(cfg, graphs)
		var mask := PlanetRelief._wrap(generator.noise_graph)
		_check(mask.compile().get("success", false), "Compila la máscara de " + name)
		if name == "tree_generator_green":
			_check(not _has_patch(mask, meadow), "La pradera no amplía el bosque")
			continue
		_check(generator.min_height > planet.radius - 30.0 and generator.min_height_falloff > 0.0
			and generator.min_height + generator.min_height_falloff <= planet.radius - 17.0,
			name + " pasa gradualmente de la playa a la pradera baja")
		_check(_has_patch(mask, meadow) and _has_patch(mask, meadow.bounce(Vector3.UP)),
			name + " llega a las praderas templadas de ambos hemisferios")
		_check(not _has_patch(mask, Vector3.RIGHT * surface) and not _has_patch(mask, Vector3.UP * surface),
			name + " respeta el desierto y el casquete polar")


func _has_patch(mask: VoxelGeneratorGraph, center: Vector3) -> bool:
	var buf := VoxelBuffer.new()
	buf.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	buf.create(32, 1, 1)
	mask.generate_block(buf, Vector3i(center.round()) - Vector3i(16, 0, 0), 0)
	for x in 32:
		if buf.get_voxel_f(x, 0, 0, VoxelBuffer.CHANNEL_SDF) > 0.0:
			return true
	return false


func _check_wind(planet: Planet) -> void:
	planet.wind_direction = Vector3.RIGHT
	planet.wind_speed_mps = 8.0
	planet.grass_wind.move(0.25, Vector3.UP)
	var first := planet.grass_wind.offset
	_check(first.x > 0.0 and first.y == 0.0 and first.z == 0.0, "La ráfaga viaja a favor del viento")
	planet.wind_direction = Vector3.BACK
	planet.weather_wind_speed_multiplier = 2.0
	planet.grass_wind.move(0.25, Vector3.UP)
	var turned := planet.grass_wind.offset
	_check(turned.x == first.x and turned.z > first.x and turned.z < 7.0 * 0.25,
		"El giro conserva el recorrido y la ráfaga acelera con un límite")
	planet.grass_wind.move(0.25, Vector3.BACK)
	_check(planet.grass_wind.offset == turned, "El viento radial no arrastra la hierba")
	planet.weather_wind_speed_multiplier = 1.0
	planet.wind_direction = Vector3.LEFT
	planet.grass_wind.move(0.5, Vector3.UP)
	_check(is_equal_approx(planet.grass_wind.offset.x, GrassWind.PERIOD - first.x),
		"El campo se envuelve por periodos completos incluso a contraviento")


func _check_contact(planet: Planet) -> void:
	var start := Vector3(30000, 0, 0)
	planet.update_grass_contact(0.1, start)
	_check(planet.grass_wind.trail_end == start, "Al aparecer no hay estela")
	var foot := start + Vector3.FORWARD * 4.0
	planet.update_grass_contact(0.1, foot)
	var behind := planet.grass_wind.trail_end
	_check(behind.z > foot.z and behind.distance_to(foot) <= 2.201, "La estela queda detrás y tiene límite")
	planet.update_grass_contact(0.5, foot)
	_check(planet.grass_wind.trail_end.distance_to(foot) < behind.distance_to(foot) * 0.25,
		"La hierba se levanta al parar")
	var jump := start + 40.0 * Vector3.RIGHT
	planet.update_grass_contact(0.1, jump)
	_check(planet.grass_wind.trail_end == jump, "Un teletransporte no barre la pradera")
	planet.update_grass_contact(0.1, Vector3.INF)
	_check(not planet.grass_wind.trail_end.is_finite(), "El vuelo libre borra la estela")


func _check_generator_cache(vegetation: Dictionary) -> void:
	var cache := {}
	var planet := Planet.new(VoxelLodTerrain.new())
	planet.radius = 30000.0
	var entry: Dictionary = vegetation.items.filter(func(i): return i.has("grass_lods"))[0].duplicate(true)
	entry.lod_index = [0, 1]
	entry.generator = [entry.generator[0]]
	var lib := planet.voxel_instancer.library
	for i in 2:
		await planet.vegetation.load_item(i, entry, vegetation.generators, [], cache)
	var first := lib.get_item(0).generator
	_check(first == lib.get_item(2).generator, "Las variantes comparten el generador de la misma banda")
	_check(first != lib.get_item(1).generator, "Cada banda conserva su generador")
	var scale_before := first.max_scale
	entry.height_m = [1.0, 2.0]
	await planet.vegetation.load_item(2, entry, vegetation.generators, [], cache)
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
		planet.vegetation.set_mesh_lod_ratios(item, ratios)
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
	var view: float = planet.vegetation.lod_view_distance(item.lod_index)
	var reach: float = float(planet.vegetation.block_size(item.lod_index)) * 0.866
	if "mesh_lod_range_from_bounds" in item:
		view = item.mesh_lod_range_from_bounds
		reach = 0.0
		_check(view >= float(material.get_shader_parameter("fade_end")), "La caja cubre el fundido de salida")
		if item.lod_index < 2:
			_check(_mesh_lod(item.get_mesh(3)) > _mesh_lod(item.get_mesh(0)),
				"Se retiran las hojas ocultas de la banda %d" % item.lod_index)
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
