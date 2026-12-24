@tool
class_name ForestBands
extends RefCounted

## El bosque por bandas: el árbol cercano con su geometría (TreeDetailRenderer), su impostor y, más allá,
## bandas solo de impostores, sembradas en los mismos sitios.

## Paso radial de la rejilla del SDF. Las tres bandas deben probar las mismas alturas.
const SDF_STEP := 4.0
## Densidad de cada banda de impostores lejanos respecto a la del bosque (la última se repite).
const FAR_DENSITY := [1.0, 1.0]
## Dispersión de los relevos y del límite exterior, como fracción del alcance de cada banda.
const FAR_SPREAD := 0.1
## Sombra de la primera banda lejana: empieza a apagarse en x (m, o 50 m después del relevo si
## queda más lejos) y tarda y metros en desaparecer.
const FAR_SHADOW_FADE := Vector2(500.0, 150.0)

var _planet: Planet
## Items de impostores lejanos pendientes: se registran al final (ver register_far_items).
var _far_items: Array[Callable] = []


func _init(planet: Planet) -> void:
	_planet = planet


## Antes de cargar otra vez la vegetación.
func clear() -> void:
	_far_items.clear()


## Árboles Branching ("tree_lods": {}): un solo item en la banda lejana (4) con el impostor
## octaédrico, la colisión, la tala y los posaderos. La geometría cercana la dibuja
## TreeDetailRenderer en las posiciones de los cuerpos que el instancer crea para cada árbol
## cercano, con el LOD elegido por la distancia real de cada árbol y fundidos por árbol
## (TreeDetailRenderer.LOD_FADES, impostor más allá).
## Más allá del alcance de la banda 4, items solo de impostores en las bandas siguientes (sin
## colisión) prolongan el bosque. "far_bands" en tree_lods activa por defecto las bandas 5 y
## 6 (hasta ~1,3 km con bloques de 512 m en la banda 4). Con 0 se desactivan.
## Antes había una banda cercana aparte: el instancer genera posiciones distintas en cada
## item (su semilla lleva el id), así que en el relevo unos árboles se cambiaban por otros.
## La distancia de colisión (por chunk) debe cubrir el último fundido del detalle.
func register(i: int, item: Dictionary, shared_data: Dictionary, generator_config: Dictionary,
		graph_functions: Array, graph_cache: Dictionary) -> void:
	var lm: Array = shared_data.lod_meshes
	if lm.size() != 4:
		push_error("Árbol sin cuatro LODs: " + str(item.scene))
		return
	var wind_speed: float = float(item.get("wind_speed", 0.0))
	var band: int = int(item.tree_lods.get("band", 4))
	var impostor: Mesh = lm[3]
	var scene_name: String = str(item.scene).get_file().get_basename()
	if TreeOctaImpostor.has_atlases(scene_name):
		var foliage: ShaderMaterial = null
		for s in lm[0].get_surface_count():
			var material = lm[0].surface_get_material(s)
			if material is ShaderMaterial and material.shader.resource_path.ends_with("tree_foliage.gdshader"):
				foliage = material
		impostor = TreeOctaImpostor.build_mesh(lm[TreeOctaImpostor.SOURCE_LOD], scene_name, foliage)
	var far_bands: int = SettingsManager.forest_far_bands(int(item.tree_lods.get("far_bands", 2)))
	var fade: Dictionary = TreeDetailRenderer.impostor_fade()
	var handoff := _band_reach(band)
	fade["fade_out_start"] = handoff.x
	fade["fade_out_end"] = handoff.y
	fade["fade_out_spread"] = handoff.y * FAR_SPREAD
	var data: Dictionary = shared_data.duplicate()
	data.lod_meshes = _band_meshes([impostor, impostor, impostor, impostor], fade, wind_speed)
	data.impostor_fade_end = handoff.y + fade.fade_out_spread
	data.effective_mesh = null
	var generator := _planet.vegetation.generators.build(generator_config, graph_functions, band, graph_cache)
	_planet.vegetation.apply_item_height(generator, item, shared_data)
	_use_lattice(generator, item, generator_config)
	var library_id: int = _planet.vegetation.next_library_id
	_planet.vegetation.register_multi_mesh_item(i, item, data, generator, band)

	var far_density: Array = item.tree_lods.get("far_density", FAR_DENSITY)
	for k in far_bands:
		_far_items.append(_register_far_item.bind(i, item, shared_data, generator_config,
			graph_functions, graph_cache, impostor, band, band + k + 1, float(far_density[mini(k, far_density.size() - 1)])))

	var detail: Array = []
	for lod in 3:
		detail.append(_band_meshes([lm[lod]], TreeDetailRenderer.lod_fade(lod), wind_speed)[0])
	if _planet.vegetation.tree_detail_renderer == null:
		_planet.vegetation.tree_detail_renderer = TreeDetailRenderer.new(_planet.voxel_instancer)
		_planet.voxel_terrain.add_child(_planet.vegetation.tree_detail_renderer)
	_planet.vegetation.tree_detail_renderer.register_item(library_id, detail)


## Registra los items de impostores lejanos después de toda la vegetación. La semilla del
## instancer lleva el id del item: intercalados, desplazaban los ids de los siguientes y
## cambiaban las posiciones de todos los árboles (y de lo que se registra después) al añadir o
## quitar bandas lejanas. Con ids fuera de la secuencia (10000+) el instancer no generaba nada.
func register_far_items() -> void:
	for register in _far_items:
		register.call()
	_far_items.clear()


## Impostores sin cuerpos ni tala. Entran donde sale la banda anterior y se desvanecen
## antes del borde escalonado de sus propios bloques.
func _register_far_item(i: int, item: Dictionary, shared_data: Dictionary,
		generator_config: Dictionary, graph_functions: Array, graph_cache: Dictionary,
		impostor: Mesh, band: int, far_band: int, density_factor: float) -> void:
	var handoff: Vector2 = _band_reach(far_band - 1)
	var reach: Vector2 = _band_reach(far_band)
	# La primera banda lejana empieza donde la banda 4 todavía se ve grande (285-325 m con sus
	# bloques de 512 m): conserva la paralaje y la sombra, que recoge del relevo con el mismo
	# tramado y apaga poco a poco (FAR_SHADOW_FADE). Sin ella, en el relevo se cortaban la sombra
	# en el suelo y la de las copas y se veía un anillo más claro. La siguiente banda, ni lo uno
	# ni lo otro: a esa distancia cada árbol son pocos píxeles.
	var first_far: bool = far_band == band + 1
	var fade := {"fade_in_start": handoff.x, "fade_in_end": handoff.y,
		"fade_in_spread": handoff.y * FAR_SPREAD,
		"fade_out_start": reach.x, "fade_out_end": reach.y,
		"fade_out_spread": reach.y * FAR_SPREAD, "depth_parallax": first_far}
	if first_far:
		var shadow_start: float = maxf(FAR_SHADOW_FADE.x, handoff.y + 50.0)
		fade["shadow_fade_out_start"] = shadow_start
		fade["shadow_fade_out_end"] = shadow_start + FAR_SHADOW_FADE.y
	var data: Dictionary = shared_data.duplicate()
	data.lod_meshes = _band_meshes([impostor, impostor, impostor, impostor], fade, 0.0)
	data.impostor_fade_end = reach.y + fade.fade_out_spread
	data.effective_mesh = null
	data.collision_shapes = []
	data.perch_data = {}
	var far_item: Dictionary = item.duplicate()
	far_item.erase("collision_distance_m")
	far_item.instance_as_scene = false
	far_item.cast_shadow = first_far and item.get("cast_shadow", true)
	# La banda de dibujo cambia, la de siembra no. De lo contrario el límite de LOD de los
	# claros de sendas y poblados deja pasar árboles lejanos que desaparecen al acercarse.
	var generator := _planet.vegetation.generators.build(generator_config, graph_functions, band, graph_cache)
	_planet.vegetation.apply_item_height(generator, item, shared_data)
	# La malla de cada banda se separa del SDF el doble que la anterior: la búsqueda de la
	# superficie crece igual o los árboles lejanos flotaban sobre las lomas.
	if generator.snap_to_generator_sdf_enabled:
		generator.snap_to_generator_sdf_search_distance *= float(1 << (far_band - band))
	_use_lattice(generator, item, generator_config)
	# Menos árboles y más grandes, con la misma cobertura (densidad x escala²): la caja de la
	# banda llega hasta la cámara y la mayoría de sus instancias quedan colapsadas fuera de su
	# tramo, pero cuestan igual en la GPU.
	if density_factor <= 0.0:
		generator.density = 0.0
	elif density_factor < 1.0:
		# Con otra densidad la rejilla es otra: esta banda ya no repite los árboles de la anterior.
		push_warning("far_density < 1: la banda %d no repite los árboles de la anterior" % far_band)
		generator.density *= density_factor
		generator.min_scale /= sqrt(density_factor)
		generator.max_scale /= sqrt(density_factor)
	_planet.vegetation.register_multi_mesh_item(i, far_item, data, generator, far_band)


## Árboles en las tres bandas con la misma siembra: EMIT_FROM_SURFACE_LATTICE (fork del módulo,
## rama mejoras-landnam) saca las posiciones de una rejilla fija sobre la esfera, no de la malla
## de cada LOD, y los aleatorios de cada árbol (filtros, giro, escala) de su punto. Con la misma
## semilla y densidad, las bandas 4, 5 y 6 dibujan los mismos árboles: antes cada banda sembraba
## al azar sobre su malla y en los relevos entre bandas unos árboles se desvanecían y
## aparecían otros en otro sitio. La semilla sale de la escena y del generador: estable aunque
## cambie el orden de los items. Sin el modo (motor sin el fork) se queda la siembra de antes.
func _use_lattice(generator: VoxelInstanceGenerator, item: Dictionary, generator_config: Dictionary) -> void:
	if not ClassDB.class_has_integer_constant("VoxelInstanceGenerator", "EMIT_FROM_SURFACE_LATTICE"):
		return
	generator.emit_mode = ClassDB.class_get_integer_constant("VoxelInstanceGenerator", "EMIT_FROM_SURFACE_LATTICE")
	generator.set("lattice_seed", hash([str(item.scene), str(generator_config.name)]) & 0x7fffffff)
	generator.set("lattice_radius", _planet.radius)
	if generator.snap_to_generator_sdf_enabled:
		# El módulo redondea la primera muestra al múltiplo del paso más próximo. Un
		# intervalo extra cubre el desplazamiento de hasta medio paso en cada extremo.
		var reach := generator.snap_to_generator_sdf_search_distance
		var intervals := ceili(2.0 * reach / SDF_STEP) + 1
		generator.snap_to_generator_sdf_search_distance = 0.5 * intervals * SDF_STEP
		generator.snap_to_generator_sdf_sample_count = intervals + 1


## Alcance de diseño de los árboles. El borde visible termina media diagonal antes para
## cubrir incluso un árbol situado en la esquina del bloque más cercana a la cámara.
func _band_reach(band: int) -> Vector2:
	var end := _planet.voxel_terrain.lod_distance * (1 << band) - _planet.vegetation.block_size(band) * sqrt(3.0) * 0.5
	return Vector2(end - 40.0, end)


## Los cuatro slots dibujan el mismo impostor. Mantener el bloque mientras alguna instancia
## pueda seguir en el fundido. Reservar el desplazamiento del ajuste al SDF y otros 8 m
## para el barrido de bloques del instancer al volar.
func set_impostor_range(item, band: int, fade_end: float, generator: VoxelInstanceGenerator) -> void:
	var reach := fade_end + 8.0
	if generator.snap_to_generator_sdf_enabled:
		reach += generator.snap_to_generator_sdf_search_distance + SDF_STEP * 0.5
	if "mesh_lod_range_from_bounds" in item:
		item.set("mesh_lod_range_from_bounds", reach)
		_planet.vegetation.set_mesh_lod_ratios(item, [1.0, 1.0, 1.0, 1.0])
		item.hide_beyond_max_lod = true
		return

	# Motores anteriores miden desde el centro. VoxelLodTerrain::get_lod_distances
	# usa 496 m en banda 4 con detalle medio, frente a los 768 m de diseño.
	var base := _planet.voxel_terrain.lod_distance
	if _planet.voxel_terrain.streaming_system == VoxelLodTerrain.STREAMING_SYSTEM_CLIPBOX:
		base += _planet.voxel_terrain.secondary_lod_distance * (1 << band)
	var ratio := (reach + _planet.vegetation.block_size(band) * sqrt(3.0) * 0.5) / base
	item.hide_beyond_max_lod = ratio <= 2.0
	ratio = minf(2.0, ratio)
	_planet.vegetation.set_mesh_lod_ratios(item, [ratio, ratio, ratio, ratio])


## Copia las mallas con materiales propios (fundido por distancia) y los registra para
## recibir sol, planeta y viento. Una malla repetida comparte copia.
func _band_meshes(meshes: Array, fade: Dictionary, wind_speed: float) -> Array:
	var mesh_copies: Dictionary = {}
	var material_copies: Dictionary = {}
	var result: Array = []
	for mesh in meshes:
		if mesh_copies.has(mesh):
			result.append(mesh_copies[mesh])
			continue
		var copy: ArrayMesh = mesh.duplicate()
		for s in copy.get_surface_count():
			var material = copy.surface_get_material(s)
			if not (material is ShaderMaterial):
				continue
			var dup: ShaderMaterial = material_copies.get(material)
			if dup == null:
				dup = material.duplicate()
				for key in fade:
					dup.set_shader_parameter(key, fade[key])
				material_copies[material] = dup
				_planet.materials.add_vegetation(dup, wind_speed)
			copy.surface_set_material(s, dup)
		mesh_copies[mesh] = copy
		result.append(copy)
	return result
