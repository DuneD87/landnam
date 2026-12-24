extends Node

const Builder = preload("res://scripts/planet/understory_geometry.gd")
## Siembra única hasta la banda 2: los arbustos y las plantas altas de la jungla.
const SHRUBS := ["round_shrub_generator", "willow_shrub_generator", "flowering_shrub_generator",
	"jungle_tree_ferns", "jungle_heliconia", "jungle_elephant_ear"]
const JUNGLE := ["jungle_ferns", "jungle_broadleaf"]
var _failures: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var config := JSON.new()
	if config.parse(FileAccess.get_file_as_string("res://data/planet/planet_earth.json")) != OK:
		push_error(config.get_error_message())
		get_tree().quit(1)
		return
	var vegetation: Dictionary = config.data.vegetation_settings
	# El constructor también genera cultivos de los campos, sin prefab planetario.
	var species_paths := {}
	for entry in vegetation.items:
		if entry.has("understory_lods"):
			species_paths[entry.scene.get_file().get_basename()] = entry.scene
	for shrub in ["round_shrub", "willow_shrub", "flowering_shrub", "dwarf_birch"]:
		_check(species_paths.has(shrub), "Arbusto registrado en la Tierra: " + shrub)
	for species in species_paths:
		var started: int = Time.get_ticks_usec()
		var meshes: Array = Builder.build(species)
		_check(meshes.size() == 4, "Cuatro LODs: " + species)
		_check(Builder.build(species)[0] == meshes[0], "Mallas compartidas, sin reconstrucción")
		var counts: Array = []
		var previous: int = 1000000
		for mesh in meshes:
			var arrays: Array = mesh.surface_get_arrays(0)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
			var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			_check(indices.size() < previous and indices.size() > 0, "LOD reduce triángulos: " + species)
			previous = indices.size()
			counts.append(indices.size() / 3)
			var valid: bool = vertices.size() == normals.size() and colors.size() == vertices.size()
			for i in vertices.size():
				valid = valid and vertices[i].is_finite() and normals[i].is_finite()
				valid = valid and normals[i].length_squared() > 0.9
				valid = valid and uv2[i].x >= 0.0 and uv2[i].x <= 1.0 and uv2[i].y == 1.0
				# El alfa marca la pieza para las estaciones: hoja (1), tallo (0,75) o flor (0,5).
				var part: float = colors[i].a
				valid = valid and (absf(part - 1.0) < 0.01 or absf(part - 0.75) < 0.01 or absf(part - 0.5) < 0.01)
			for i in range(0, indices.size(), 3):
				var a: int = indices[i]
				var b: int = indices[i + 1]
				var c: int = indices[i + 2]
				valid = valid and a >= 0 and b >= 0 and c >= 0 and maxi(a, maxi(b, c)) < vertices.size()
				var face: Vector3 = (vertices[b] - vertices[a]).cross(vertices[c] - vertices[a])
				valid = valid and face.length_squared() > 1e-16
				valid = valid and face.dot(normals[a] + normals[b] + normals[c]) <= 0.0000001
			_check(valid, "Geometría, colores y atributos válidos: " + species)
			var custom = arrays[Mesh.ARRAY_CUSTOM0]
			var morph_valid: bool = custom is PackedFloat32Array and custom.size() == vertices.size() * 4
			if morph_valid:
				var level: int = counts.size() - 1
				for i in vertices.size():
					var packed: int = int(custom[i * 4 + 3])
					# Cada pieza conoce el LOD de su malla y sigue al menos hasta él.
					morph_valid = morph_valid and packed >> 2 == level and (packed & 3) >= level
				# El shader colapsa la pieza entera al salir de su último LOD.
				for i in range(0, indices.size(), 3):
					var lod_code: float = custom[indices[i] * 4 + 3]
					morph_valid = morph_valid and lod_code == custom[indices[i + 1] * 4 + 3] \
						and lod_code == custom[indices[i + 2] * 4 + 3]
			_check(morph_valid, "Datos de morph por vértice: " + species)
			_check(mesh.get_aabb().size.y > 0.25 and mesh.get_aabb().size.y < 2.0, "Escala en metros: " + species)
		var material: ShaderMaterial = meshes[0].surface_get_material(0)
		_check(material.get_shader_parameter("lod_width_growth") == Builder.WIDTH_GROWTH, "Morph con el ensanchado de la geometría")
		_check(counts[0] < 6000, "Presupuesto cercano: " + species)
		_check(counts[3] < counts[0] * 0.35, "Presupuesto lejano: " + species)
		var scene := load(species_paths[species]) as PackedScene
		_check(scene != null, "Prefab del planeta: " + species)
		if scene == null:
			continue
		var prefab := scene.instantiate()
		_check(prefab.get_child(0).mesh == meshes[0], "Prefab carga su especie sin entrar al árbol")
		prefab.free()
		print("UNDERSTORY ", species, " triangles=", counts, " build_ms=", (Time.get_ticks_usec() - started) / 1000.0)
	var distance_setting = SettingsManager.value("graphics/grass_distance")
	Settings.set_value("graphics/grass_distance", 2)
	await _integration(vegetation, species_paths.size(), config.data.climate_settings)
	for distance in [0, 1]:
		Settings.set_value("graphics/grass_distance", distance)
		await _integration(vegetation, species_paths.size(), config.data.climate_settings, true)
	Settings.set_value("graphics/grass_distance", distance_setting)
	print("UNDERSTORY TESTS: %d failures" % _failures)
	get_tree().quit(1 if _failures else 0)


func _integration(vegetation: Dictionary, species_count: int, climate: Dictionary, shrubs_only := false) -> void:
	var planet := Planet.new(VoxelLodTerrain.new())
	planet.radius = 30000.0
	planet.climate = ClimateField.new(climate, planet.radius)
	# Sin campo fluvial el planeta omite las especies de ribera.
	var river_generators := {}
	for config in vegetation.generators:
		if config.has("river_band"):
			river_generators[config.name] = true
	var expected := []
	for i in vegetation.items.size():
		var entry: Dictionary = vegetation.items[i]
		if not entry.has("understory_lods") or (shrubs_only and entry.generator[0] not in SHRUBS + JUNGLE):
			continue
		await planet.vegetation.load_item(i, entry, vegetation.generators, vegetation.hemisphere_graph_function)
		# Varias especies se registran con generadores distintos para pradera y tundra.
		for generator in entry.generator:
			if river_generators.has(generator):
				continue
			if generator in JUNGLE:
				expected.append({"generator": generator, "band": mini(SettingsManager.grass_max_band(), 1), "pickup": true})
				continue
			if generator in SHRUBS:
				expected.append({"generator": generator, "band": mini(SettingsManager.grass_max_band(), 2), "pickup": true})
				continue
			for band in entry.lod_index:
				if band <= SettingsManager.grass_max_band():
					expected.append({"generator": generator, "band": int(band), "pickup": entry.get("pickup", false)})
	_check(planet.vegetation.next_library_id == expected.size() and expected.size() >= (SHRUBS.size() if shrubs_only else species_count),
		"%d especies, %d bandas registradas" % [species_count, expected.size()])
	_check(planet.materials.vegetation.size() == expected.size(), "Materiales reciben el clima")
	var bands := {}
	for id in mini(planet.vegetation.next_library_id, expected.size()):
		var item = planet.voxel_instancer.library.get_item(id)
		var spec: Dictionary = expected[id]
		_check(item.lod_index == spec.band and item.scene == null, "Banda de multimalla")
		if spec.pickup:
			_check(not item.collision_shapes.is_empty() and item.collision_layer == PhysicsLayers.PICKUP,
				"Recogida cercana de " + spec.generator)
		else:
			_check(item.collision_shapes.is_empty(), "Decoración sin colisiones")
		if not bands.has(spec.generator):
			bands[spec.generator] = {}
		_check(item.generator.emit_mode == VoxelInstanceGenerator.EMIT_FROM_FACES, "Distribución por área")
		_check(item.generator.noise != null and item.generator.noise_dimension == VoxelInstanceGenerator.DIMENSION_3D, "Ruido de grupos sobre la esfera")
		_check(item.generator.noise_graph != null, "Máscara de bioma conectada")
		_check(item.generator.min_height > planet.radius - 50.0, "Vegetación por encima del mar")
		var material: ShaderMaterial = _band_material(item)
		bands[spec.generator][spec.band] = material
		if spec.generator in SHRUBS + JUNGLE:
			_check(item.generator.snap_to_generator_sdf_enabled, "Raíz ajustada al relieve")
			_check(material.get_shader_parameter("fade_in_end") == 0.0 and material.get_shader_parameter("fade_width_only"),
				"El arbusto conserva su altura y llega hasta la cámara")
			_check(material.get_shader_parameter("fade_start") >= [20.0, 40.0, 88.0][spec.band],
				"Sin fundidos intermedios al acercarse")
			var bounds: bool = spec.band == 2 and "mesh_lod_range_from_bounds" in item
			for lod in 4:
				var data: PackedFloat32Array = item.get_mesh(lod).surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0]
				_check(int(data[3]) >> 2 == (lod if bounds else 0), "Malla de arbusto según alcance")
				if bounds and lod < 3:
					var ratio: float = item.get("mesh_lod%d_distance_ratio" % lod)
					_check(ratio * item.mesh_lod_range_from_bounds > material.get_shader_parameter("lod_morph_end")[lod],
						"El bloque simplifica después de completar el morph de todas sus plantas")
		_check(material.get_shader_parameter("use_vertex_color") == true, "Paleta de hojas, tallos y flores")
		_check(material.get_shader_parameter("lod_morph_enabled") == true, "Morph de LOD activo")
		_check(item.hide_beyond_max_lod, "Los bloques más allá del relevo no se dibujan")
		if item.lod_index >= 2:
			_check(material.get_shader_parameter("fade_end") <= planet.vegetation.lod_view_distance(item.lod_index), "Fade dentro del alcance")
		for lod in 4:
			if item.get_mesh(lod).get_surface_count() > 0:
				_check(item.get_mesh(lod).surface_get_material(0) == material, "LOD mantiene material de banda")
	for shrub in SHRUBS + JUNGLE:
		_check(bands.has(shrub) and bands[shrub].size() == 1, "Una sola siembra de " + shrub)
	for generator in bands:
		if generator in SHRUBS + JUNGLE:
			continue
		var levels: Dictionary = bands[generator]
		for level in range(1, mini(2, SettingsManager.grass_max_band()) + 1):
			_check(levels.has(level - 1) and levels.has(level), "Bandas consecutivas por generador")
			if not levels.has(level - 1) or not levels.has(level):
				continue
			var out_mat: ShaderMaterial = levels[level - 1]
			var in_mat: ShaderMaterial = levels[level]
			_check(out_mat.get_shader_parameter("fade_start") == in_mat.get_shader_parameter("fade_in_start"), "Relevo coordinado")
			_check(out_mat.get_shader_parameter("fade_end") == in_mat.get_shader_parameter("fade_in_end"), "Relevo sin hueco")
	planet.voxel_instancer.free()
	planet.voxel_terrain.free()
	planet.free()
	await get_tree().process_frame


## La banda lejana puede empezar por una malla vacía (bloques ocultos por el relevo).
func _band_material(item) -> ShaderMaterial:
	for lod in 4:
		if item.get_mesh(lod).get_surface_count() > 0:
			return item.get_mesh(lod).surface_get_material(0)
	return null


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)
