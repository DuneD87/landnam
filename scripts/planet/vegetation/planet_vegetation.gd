@tool
class_name PlanetVegetation
extends RefCounted

## La vegetación de un planeta: registra en el VoxelInstancer los items del JSON (árboles, hierba, rocas,
## flora marina) y lleva qué es cada id de la biblioteca. Los generadores los monta VegetationGenerators;
## las mallas, VegetationSources; las bandas de distancia, GrassBands y ForestBands.

const GrassGeometryLods = preload("res://scripts/planet/grass_geometry_lods.gd")

## Shader de follaje de doble cara (LOD cercano); los lejanos llevan su variante de una cara.
const _TWIG_SHADER_PATH := "res://shaders/transparent_material_shader.gdshader"

var generators: VegetationGenerators
var forest: ForestBands
## Geometría cercana de los árboles Branching (ver ForestBands.register).
var tree_detail_renderer: TreeDetailRenderer = null
## Tala de los árboles: hachazos, caídas y tocones.
var tree_felling: TreeFelling = null
## Picar las rocas: se parten en trozos que se pican en piedras.
var rock_mining: RockMining = null

## library_id -> una suelta de los items que la tienen (Item: lo que se tala o se pica).
var item_scenes: Dictionary
## library_id -> PackedScene plantilla de los items interactivos (los que se talan) sin instanciar
## nada en el módulo (ver register_multi_mesh_item).
var item_packed_scenes: Dictionary
## library_id -> baked local branch anchors and wood BVH, shared across instances.
var tree_perch_catalog: Dictionary = {}
## library_id -> id del item que da al recogerlo con la tecla de acción ("pickup" y "pickup_item" en
## el JSON: ramas caídas y piedras pequeñas). Llevan colisión solo cerca, en PhysicsLayers.PICKUP.
var pickup_library_ids: Dictionary = {}
var next_library_id: int = 0
## El relieve horneado, para sembrar los arrecifes (register_sea_rocks); null si el terreno no lo lleva.
var sea_relief: Image

var _planet: Planet
var _baker: VegetationBaker
var _grass: GrassBands
## Malla de la mata -> sus cuatro niveles (GrassGeometryLods).
var _grass_lods: Dictionary = {}
var _twig_singleside_shader: Shader = null
## Si hay items de flora sumergida ("underwater"): entonces vive un MarineFloraView.
var _has_marine_flora := false
var _marine_view: MarineFloraView


func _init(planet: Planet) -> void:
	_planet = planet
	_baker = VegetationBaker.new(planet)
	generators = VegetationGenerators.new(planet)
	_grass = GrassBands.new(planet)
	forest = ForestBands.new(planet)
	tree_felling = TreeFelling.new(planet)
	planet.voxel_terrain.add_child(tree_felling)
	rock_mining = RockMining.new(planet)
	planet.voxel_terrain.add_child(rock_mining)


## Si el planeta tiene hierba: solo entonces manda el viento de sus shaders (GrassWind).
func has_grass() -> bool:
	return not _grass_lods.is_empty()


func load_all() -> void:
	var configs = _planet.definition.vegetation.generators
	var graph_functions = _planet.definition.vegetation.hemisphere_graph_function
	_planet.voxel_instancer.library.clear()
	item_scenes.clear()
	item_packed_scenes.clear()
	tree_perch_catalog.clear()
	pickup_library_ids.clear()
	tree_felling.clear_species()
	if tree_detail_renderer != null:
		tree_detail_renderer.queue_free()
		tree_detail_renderer = null
	_planet.materials.vegetation.clear()
	_grass_lods.clear()
	generators.clear()
	next_library_id = 0
	forest.clear()
	_has_marine_flora = false
	register_sea_rocks()

	# async: load_item hornea el impostor LOD3 de los árboles con await
	# (render-to-texture). load_all se lanza como corrutina desde planet_loader
	# (fire-and-forget): la vegetación se registra en los primeros frames sin bloquear la
	# carga del planeta. Los items sin impostor (rocas, arbustos, grass) no suspenden.
	var generator_cache := {}
	var graph_cache := {}
	generators.compile_graphs(graph_functions, graph_cache)
	var extra_grass: Array[Callable] = []
	for i in _planet.definition.vegetation.items.size():
		await load_item(i, _planet.definition.vegetation.items[i], configs, graph_functions,
			generator_cache, graph_cache, extra_grass.append)
	forest.register_far_items()
	for register in extra_grass:
		register.call()
	generators.wait_all()
	rock_mining.prepare()
	_setup_marine_view()


func load_item(i: int, item, generator_configs, graph_functions, generator_cache: Dictionary = {},
		graph_cache: Dictionary = {}, defer_patch: Callable = Callable()) -> void:
	var configs := generators.configs_for(item, generator_configs)
	if configs.is_empty():
		return

	var lod_indices: Array = normalize_lod_indices(item.get("lod_index", 0))

	var shared_data = VegetationSources.load_item(i, item)
	if shared_data.is_empty():
		return

	# Item de tarjeta de parche: la malla registrada no es la mata sino el parche
	# horneado, y su material ya se registra dentro del bake. La mata original solo
	# sirve de fuente para el horneado, así que deja de registrarse.
	var patch_cfg: Dictionary = item.get("grass_patch", {})
	# El sotobosque trae sus propias mallas; comparte con la hierba solo el relevo
	# de bandas, material, viento e iluminación.
	var grass_cfg: Dictionary = item.get("grass_lods", item.get("understory_lods", {}))
	var patches := grass_cfg.has("patch_mesh")
	if item.has("grass_lods") and not patches:
		var source_mesh: Mesh = shared_data.effective_mesh
		if not _grass_lods.has(source_mesh):
			_grass_lods[source_mesh] = GrassGeometryLods.build(source_mesh)
		shared_data.lod_meshes = _grass_lods[source_mesh]
		if shared_data.lod_meshes.size() != 4:
			return
	if item.has("understory_lods") and shared_data.lod_meshes.size() != 4:
		push_error("El sotobosque necesita cuatro LODs: " + str(item.scene))
		return
	if not patch_cfg.is_empty():
		var card := await _baker.bake_grass_patch(shared_data.effective_mesh, patch_cfg)
		if card == null:
			return
		shared_data.lod_meshes = [card, card, card, card]
		shared_data.effective_mesh = null

	# Fuera de las rutas de hierba, LOD3 = impostor (aspa) para árboles Tree3D.
	# Se hornea UNA vez por item, antes del bucle
	# de registro, para que set_mesh(lm[3], 3) instale el impostor directamente (sin hot-swap).
	var lm: Array = shared_data.lod_meshes
	if patch_cfg.is_empty() and grass_cfg.is_empty():
		var octa_impostor: bool = item.has("tree_lods") \
			and TreeOctaImpostor.has_atlases(str(item.scene).get_file().get_basename())
		if lm.size() == 4 and item.get("lod3_impostor", true) and not octa_impostor:
			var impostor := await _baker.bake_tree_impostor(lm[0])
			if impostor != null:
				lm[3] = impostor

		# Variantes de material por mesh-LOD (una cara en los lejanos, tinte de debug).
		# Aquí y no en el registro: el item se registra una vez por banda y duplicaría.
		if lm.size() == 4 and not item.has("tree_lods"):
			_apply_lod_material_variants(lm, item.wind_speed if item.has("wind_speed") else 0.0)

	var emit_as_scene: bool = item.get("instance_as_scene", false)

	# Hierba y sotobosque siguen las opciones gráficas: menos densidad y, de cerca a lejos, se
	# quitan bandas enteras (la última que queda ya se desvanece en su propio alcance).
	var ground_cover: bool = not grass_cfg.is_empty() or not patch_cfg.is_empty()
	var cover_density: float = 1.0
	if ground_cover:
		cover_density = SettingsManager.grass_density_scale()
		var last_band := SettingsManager.grass_max_band(patches)
		lod_indices = lod_indices.filter(func(lod: int) -> bool: return lod <= last_band)
		if lod_indices.is_empty():
			return
		# Los arbustos y las plantas de ribera conservan una sola raíz desde
		# los pies de la cámara hasta la distancia elegida.
		if grass_cfg.get("single_band", false):
			lod_indices = [lod_indices.max()]

	for generator_config in configs:
		if item.has("tree_lods"):
			forest.register(i, item, shared_data, generator_config, graph_functions, graph_cache)
			continue

		for lod_index in lod_indices:
			# Las variantes de roca y rama comparten el generador ya compilado durante esta
			# carga. La semilla depende del id del item. Con height_m la escala depende de
			# la malla, así que cada variante necesita su propio generador.
			var key := [generator_config.name, lod_index, cover_density, patches]
			var generator: VoxelInstanceGenerator
			if not item.has("height_m"):
				generator = generator_cache.get(key)
			if generator == null:
				generator = generators.build(generator_config, graph_functions, lod_index, graph_cache)
				generator.density *= cover_density
				if patches:
					# Una tarjeta cubre varias matas. La más lejana se ensancha
					# sin aumentar la altura y necesita menos instancias.
					generator.density /= 4.0 if lod_index == 2 else 8.0
					generator.vertical_alignment = 0.25
				if item.has("height_m"):
					apply_item_height(generator, item, shared_data)
				else:
					generator_cache[key] = generator
			var band_data: Dictionary = shared_data
			if patches:
				band_data = _grass.build_patch(shared_data, grass_cfg, lod_index, float(item.get("wind_speed", 0.2)))
				# Conservar los ids (y las semillas) del resto del planeta. Solo
				# la banda 2 de Larga ya tenía un sitio entre los demás items.
				if defer_patch.is_valid() and (lod_index == 3 or SettingsManager.grass_max_band() < 2):
					defer_patch.call(register_multi_mesh_item.bind(i, item, band_data, generator, lod_index))
					continue
			elif not grass_cfg.is_empty():
				band_data = shared_data.duplicate()
				var band: Dictionary = _grass.build(shared_data.lod_meshes, grass_cfg, lod_index,
					float(item.get("wind_speed", 0.2)),
					GrassGeometryLods.WIDTH_GROWTH if item.has("grass_lods") else -1.0)
				band_data.lod_meshes = band.meshes
				band_data.lod_ratios = band.ratios
				if band.has("range_from_bounds"):
					band_data.band_range = band.range_from_bounds
				# El material de la banda ya se ha registrado en GrassBands.build.
				band_data.effective_mesh = null
			if emit_as_scene:
				_register_scene_item(item, band_data, generator, lod_index)
			else:
				register_multi_mesh_item(i, item, band_data, generator, lod_index)


## Normaliza un entero o lista de enteros a una lista de enteros no vacía.
static func normalize_lod_indices(raw) -> Array:
	var result: Array = []
	if raw is Array:
		for v in raw:
			result.append(int(v))
	else:
		result.append(int(raw))
	if result.is_empty():
		result.append(0)
	return result


func register_multi_mesh_item(i: int, item, shared_data: Dictionary,
		generator: VoxelInstanceGenerator, lod_index: int) -> void:
	var multi_mesh_item := VoxelInstanceLibraryMultiMeshItem.new()
	multi_mesh_item.generator = generator
	multi_mesh_item.lod_index = lod_index

	# 'instance_as_scene': false marca decorado estático: hierba y parches, que no se talan ni se
	# recogen. Los items que no traen la clave son interactivos, como hasta ahora.
	var interactive: bool = item.get("instance_as_scene", true)

	# Opciones gráficas: sin sombras de vegetación, o solo las de los árboles cercanos (las del
	# impostor, que es lo que proyecta a partir del LOD2, se quitan; ver TreeDetailRenderer).
	var shadows_level: int = SettingsManager.vegetation_shadows()
	var casts: bool = item.get("cast_shadow", true) and shadows_level > 0 \
		and not (shadows_level == 1 and item.has("tree_lods"))

	var lm: Array = shared_data.get("lod_meshes", [])
	if lm.size() == 4:
		# 4 mesh-LOD: cerca lm[0], lejos lm[3] (geometría simple o impostor según item).
		# El near->far lo hace el módulo
		# eligiendo la malla por bloque según distancia (cuidado: por CENTRO de bloque -> salta a
		# saltos, más notorio cuanto mayor el lod_index; es by-design del multimesh).
		multi_mesh_item.set_mesh(lm[0], 0)
		multi_mesh_item.set_mesh(lm[1], 1)
		multi_mesh_item.set_mesh(lm[2], 2)
		multi_mesh_item.set_mesh(lm[3], 3)

		var cs: Array = shared_data.get("collision_shapes", [])
		if item.get("pickup", false):
			# Se recoge (los arbustos dan fibra): solo cerca (collision_distance_m), un cuerpo en
			# PhysicsLayers.PICKUP del tamaño de la mata, para encontrarla y quitarla al cogerla. La
			# envolvente de sus miles de triángulos no hace falta.
			multi_mesh_item.collision_shapes = VegetationSources.pickup_shape(lm[0])
			multi_mesh_item.collision_layer = PhysicsLayers.PICKUP
			multi_mesh_item.collision_mask = 0
		elif not cs.is_empty():
			multi_mesh_item.collision_shapes = cs

		# Hierba y sotobosque traen los ratios de su banda ya calculados (ver
		# GrassBands.build). "mesh_lod_ratios" (4 valores) se escribe crudo, para
		# calibrar la semántica real del módulo sin la conversión desde metros.
		var band_ratios: Array = shared_data.get("lod_ratios", [])
		var raw_ratios: Array = item.get("mesh_lod_ratios", [])
		if shared_data.has("impostor_fade_end"):
			forest.set_impostor_range(multi_mesh_item, lod_index, shared_data.impostor_fade_end, generator)
		elif band_ratios.size() == 4:
			if shared_data.has("band_range"):
				multi_mesh_item.set("mesh_lod_range_from_bounds", shared_data.band_range)
			set_mesh_lod_ratios(multi_mesh_item, band_ratios)
			multi_mesh_item.hide_beyond_max_lod = true
		elif raw_ratios.size() == 4:
			set_mesh_lod_ratios(multi_mesh_item, raw_ratios)
		else:
			# Los árboles no traen distancias: son las que venían usando de hecho. Antes
			# se pedían [384, 768, 2500], pero el orden de asignación de los ratios las
			# recortaba a 0,35 / 0,6 / 1,0 de su banda (768 m).
			var dists: Array = item.get("mesh_lod_distances_m", [270, 460, 768])
			_apply_mesh_lod_distances(multi_mesh_item, lod_index, dists)
	else:
		# items sin LOD (MeshInstance directa, ProceduralRock): sin collision_shapes, dependen de
		# 'scene' para que el módulo instancie el nodo físico cerca del jugador.
		if item.get("pickup", false):
			# Se recoge: la malla y, solo cerca (collision_distance_m), un cuerpo en PhysicsLayers.PICKUP que
			# no estorba a nadie, para encontrarla y quitarla de la multimalla al cogerla.
			var mesh: Mesh = shared_data.effective_mesh
			multi_mesh_item.set_mesh(mesh, 0)
			multi_mesh_item.collision_shapes = [mesh.create_convex_shape(true, true), Transform3D.IDENTITY]
			multi_mesh_item.collision_layer = PhysicsLayers.PICKUP
			multi_mesh_item.collision_mask = 0
		elif item.get("collision", true) and (casts or VegetationSources.has_physics(shared_data.packed_scene)):
			multi_mesh_item.scene = shared_data.packed_scene
		else:
			# Decorado sin física: solo la malla. Con la escena, el módulo crea un cuerpo por
			# instancia al cargar cada bloque: unas 2300 piedras pequeñas solo alrededor del spawn.
			# También lo que no proyecta sombra y no trae física (la flora sumergida): con 'scene' el
			# módulo toma la sombra del MeshInstance3D de la escena (encendida) y no la del item, y
			# las ~45.000 matas de pradera marina junto a la costa la proyectaban (con el sol bajo,
			# de cara a él, ~60 M de triángulos y 5 ms de GPU más).
			multi_mesh_item.set_mesh(shared_data.effective_mesh, 0)

	# Flora sumergida: en su capa (la cercana o la lejana, según la banda), que la cámara deja de pintar
	# fuera del agua (MarineFloraView).
	if item.get("underwater", false):
		multi_mesh_item.render_layer = RenderLayers.MARINE_NEAR if lod_index == 0 else RenderLayers.MARINE_FAR
		_has_marine_flora = true
	elif item.has("tree_lods"):
		# El impostor, en la capa que los fuegos dejan fuera de sus sombras (VolumetricFire).
		multi_mesh_item.render_layer = RenderLayers.TREES_FAR

	if not casts:
		if "cast_shadow" in multi_mesh_item:
			multi_mesh_item.cast_shadow = RenderingServer.SHADOW_CASTING_SETTING_OFF
		else:
			push_warning("VoxelInstanceLibraryMultiMeshItem sin 'cast_shadow' en esta versión del módulo")

	# Radio (m) dentro del cual el módulo crea colliders, independiente del alcance visual: un
	# árbol de la banda 4 se sigue viendo a 700 m pero deja de llevar cuerpo físico. Además pasa
	# el alta y baja de colliders a la vía presupuestada por distancia
	# (collision_update_budget_microseconds del instancer), que la reparte entre frames en vez de
	# tirar miles de nodos en uno. El módulo compara contra la distancia al CHUNK, no a la
	# instancia, así que el corte real es más grueso que este número.
	var collision_distance: float = float(item.get("collision_distance_m", -1.0))
	if collision_distance > 0.0:
		if "collision_distance" in multi_mesh_item:
			multi_mesh_item.collision_distance = collision_distance
		else:
			push_warning("VoxelInstanceLibraryMultiMeshItem sin 'collision_distance' en esta versión del módulo")

	var library_id = next_library_id
	next_library_id += 1
	_planet.voxel_instancer.library.add_item(library_id, multi_mesh_item)
	if not shared_data.get("perch_data", {}).is_empty():
		tree_perch_catalog[library_id] = shared_data.perch_data
	if item.get("pickup", false):
		pickup_library_ids[library_id] = StringName(item.get("pickup_item", "stone_01"))

	# Plantilla del item, que marca lo que se tala (TreeFelling). Va en un dict aparte
	# y NO en multi_mesh_item.scene: ponerla ahí haría que el módulo instancie un nodo por
	# árbol cercano en cada banda de LOD (bajón de rendimiento). La colisión de los árboles
	# con LOD ya la dan collision_shapes. El decorado estático no se registra: sin plantilla,
	# no se tala aunque se le dé un hachazo.
	if interactive:
		item_packed_scenes[library_id] = shared_data.packed_scene

	var wind_speed: float = item.wind_speed if item.has("wind_speed") else 0.0

	if shared_data.registered_scene != null:
		item_scenes[library_id] = shared_data.registered_scene

	if shared_data.effective_mesh:
		for surface_idx in shared_data.effective_mesh.get_surface_count():
			var mat = shared_data.effective_mesh.surface_get_material(surface_idx)
			if mat is ShaderMaterial:
				_planet.materials.add_vegetation(mat as ShaderMaterial, wind_speed)


func _register_scene_item(item, shared_data: Dictionary, generator: VoxelInstanceGenerator, lod_index: int) -> void:
	var scene_item := VoxelInstanceLibrarySceneItem.new()
	scene_item.generator = generator
	scene_item.lod_index = lod_index
	scene_item.scene = shared_data.packed_scene

	var library_id = next_library_id
	next_library_id += 1
	_planet.voxel_instancer.library.add_item(library_id, scene_item)


## Antes del horneado asíncrono de árboles para tener las colisiones al cargar el mar.
func register_sea_rocks() -> void:
	var cfg := _planet.definition.reef_settings
	if not _planet.has_water or not cfg.get("enabled", false):
		return
	if sea_relief == null:
		return
	var band := int(cfg.get("lod_index", 4))
	var material := load("res://data/resources/rocks/rock_reef.tres").duplicate() as ShaderMaterial
	_planet.materials.add_vegetation(material, 0.0)
	for variant in SeaRocks.PROFILES.size():
		var entry := SeaRocks.library_item(variant, cfg, _planet.radius, _planet.water_radius, sea_relief, material, band)
		_planet.voxel_instancer.library.add_item(SeaRocks.FIRST_ID + variant, entry)


## La flora sumergida se pinta según dónde está la cámara (MarineFloraView): un nodo por planeta, solo
## en juego y si el planeta tiene mar y flora en él.
func _setup_marine_view() -> void:
	if Engine.is_editor_hint():
		return
	var wanted := _has_marine_flora and _planet.has_water
	if wanted and _marine_view == null:
		_marine_view = MarineFloraView.new()
		_marine_view.name = "MarineFloraView"
		_planet.add_child(_marine_view)
	if _marine_view != null:
		_marine_view.setup(_planet.voxel_instancer.get_parent() as Node3D, _planet.radius - _planet.water_radius, wanted)


## LOD0 conserva la doble cara; LOD1/2 usan una cara. LOD3 tiene su propio material.
## Registra los duplicados para actualizar el sol y el viento.
func _apply_lod_material_variants(lm: Array, wind_speed: float) -> void:
	if _twig_singleside_shader == null:
		_twig_singleside_shader = load("res://shaders/transparent_material_shader_singleside.gdshader")
	# clave: [material original, lod] -> duplicado, para no crear uno por superficie
	var cache: Dictionary = {}
	for lod_i in range(min(3, lm.size())):
		var mesh: Mesh = lm[lod_i]
		if mesh == null:
			continue
		var want_singleside: bool = lod_i > 0 and _twig_singleside_shader != null
		if not want_singleside:
			continue  # LOD0 conserva el material original.
		for s in mesh.get_surface_count():
			var mat = mesh.surface_get_material(s)
			if not (mat is ShaderMaterial):
				continue
			var sm := mat as ShaderMaterial
			if sm.shader == null or sm.shader.resource_path != _TWIG_SHADER_PATH:
				continue  # tronco u otro shader: no tocar
			var key: Array = [sm, lod_i]
			var dup: ShaderMaterial = cache.get(key)
			if dup == null:
				dup = sm.duplicate()
				if want_singleside:
					dup.shader = _twig_singleside_shader
				cache[key] = dup
				_planet.materials.add_vegetation(dup, wind_speed)
			mesh.surface_set_material(s, dup)


## "height_m": [min, max] fija la altura real del item en metros y sustituye la escala del
## generador. Los árboles comparten generador y sus mallas miden de 3 a 14 m: una escala
## común de 2,5 a 7,5 dejaba pinos de 90 m y olivos de 22 m, con la corteza y las hojas
## estiradas en la misma proporción.
func apply_item_height(generator: VoxelInstanceGenerator, item: Dictionary, shared_data: Dictionary) -> void:
	var heights: Array = item.get("height_m", [])
	if heights.size() != 2:
		return
	var lm: Array = shared_data.get("lod_meshes", [])
	var mesh: Mesh = lm[0] if not lm.is_empty() else shared_data.get("effective_mesh")
	if mesh == null or mesh.get_aabb().end.y <= 0.0:
		push_warning("Vegetación: height_m sin malla con altura en " + str(item.scene))
		return
	var mesh_height: float = mesh.get_aabb().end.y
	generator.min_scale = float(heights[0]) / mesh_height
	generator.max_scale = float(heights[1]) / mesh_height


## El módulo recorta cada ratio al intervalo [anterior, siguiente] con los valores que
## tiene en ese momento. Asignados en orden, un ratio mayor que el valor por defecto del
## siguiente quedaba recortado (la hierba pedía LOD0 hasta 40 m y usaba 0,35 · 48 m).
## Una pasada inversa y otra directa dejan cualquier secuencia creciente tal cual.
func set_mesh_lod_ratios(multi_mesh_item, ratios: Array) -> void:
	for order in [[3, 2, 1, 0], [0, 1, 2, 3]]:
		for k in order:
			multi_mesh_item.set("mesh_lod%d_distance_ratio" % k, float(ratios[k]))
	for k in 4:
		if not is_equal_approx(multi_mesh_item.get("mesh_lod%d_distance_ratio" % k), float(ratios[k])):
			push_error("Vegetación: el módulo no aceptó los ratios de LOD %s" % str(ratios))
			return


## Fija los 4 mesh_lodN_distance_ratio del item a partir de distancias de salto en metros.
## distances_m: [fin_LOD0, fin_LOD1, fin_LOD2] y opcionalmente [.., corte_LOD3].
## El módulo elige el mesh-LOD por bloque (cam->centro del bloque) y corta en
## ratio · get_lod_distances()[lod_index]. clamp a [0,1] y orden estrictamente creciente.
func _apply_mesh_lod_distances(multi_mesh_item, lod_index: int, distances_m: Array) -> void:
	if _planet.voxel_terrain == null:
		return
	var view_distance: float = lod_view_distance(lod_index)
	if view_distance <= 0.0:
		return

	# 4º ratio por defecto = 1.0 (LOD3 hasta el final del alcance de este lod_index)
	var ratios: Array = [1.0, 1.0, 1.0, 1.0]
	for k in range(min(distances_m.size(), 4)):
		ratios[k] = float(distances_m[k]) / view_distance

	# clamp y forzar creciente para no romper el orden que espera el módulo
	var prev := 0.0
	for k in 4:
		var r: float = clampf(ratios[k], 0.0, 1.0)
		if r <= prev:
			r = minf(prev + 0.001, 1.0)
		ratios[k] = r
		prev = r

	set_mesh_lod_ratios(multi_mesh_item, ratios)


## Alcance en metros de una banda de voxel-LOD. Prefiere get_lod_distances() del
## módulo (es lo que el propio módulo usa para cortar) y cae al cálculo manual.
func lod_view_distance(lod_index: int) -> float:
	if _planet.voxel_terrain.has_method("get_lod_distances"):
		var d = _planet.voxel_terrain.get_lod_distances()
		if d != null and lod_index < d.size():
			return float(d[lod_index])
	return float(_planet.voxel_terrain.lod_distance) * float(1 << lod_index)


## Lado de los bloques del instancer en una banda (mesh_block_size · 2^banda).
func block_size(lod_index: int) -> int:
	return int(_planet.voxel_terrain.mesh_block_size) << lod_index
