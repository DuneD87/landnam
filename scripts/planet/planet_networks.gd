@tool
class_name PlanetNetworks
extends RefCounted

## Lo que se hornea sobre el relieve de un planeta y se guarda en user://maps: los ríos (RiverField), las
## sendas (TrailField) y los poblados (SettlementField), en ese orden, porque cada uno sale del terreno
## que deja el anterior. Los enchufa al grafo del terreno y lleva las claves de sus cachés.

var _planet: Planet

## Campo de ríos horneado. Lo consume el terreno y también los grafos de densidad de vegetación,
## que sin él confunden un cauce hondo con una cueva.
var rivers: Dictionary = {}
## Campo de sendas horneado (TrailField), o {} sin sendas.
var trails: Dictionary = {}
## Poblados (SettlementField) con la imagen de su claro ("clear"), o {} sin ellos.
var settlements: Dictionary = {}
## Las imágenes del aplanado de los poblados (SettlementFlatten.images), para los grafos de vegetación.
var flatten_images: Dictionary = {}


func _init(planet: Planet) -> void:
	_planet = planet


## Hornea (o recupera del caché) el campo de ríos y lo enchufa al grafo. Devuelve true si el grafo
## cambió y hay que recompilar.
##
## El horneado necesita el relieve del propio generador, así que se hace sobre una copia limpia: la
## que se hornea lleva las imágenes neutras y no talla nada, que es justo el terreno "sin ríos" del
## que hay que deducir por dónde corre el agua.
func setup_rivers(graph_generator: VoxelGeneratorGraph) -> bool:
	if _planet.definition.river_settings.is_empty() or not bool(_planet.definition.river_settings.get("enabled", true)):
		return false
	if not _planet.has_water:
		push_warning("Planet: los ríos necesitan mar como nivel base; se quedan sin generar.")
		return false

	var height_range := float(_planet.definition.river_settings.get("height_range", 2000.0))
	var sea_level_radius := _planet.radius - _planet.water_radius
	var key := _river_cache_key(height_range)
	var path := "user://maps/%s_rivers.bin" % (_planet.entity_id if _planet.entity_id != "" else "planet")

	var field := RiverField.load_from(path, key)
	if field.is_empty():
		var started := Time.get_ticks_msec()
		# Sin cuevas, como el mapa del mundo: horneado a radio R, bajo las montañas el SDF
		# de los túneles sustituía a la altura del terreno y los cauces salían a cientos de metros por
		# debajo (luego el tallado abría un tajo hasta ellos).
		var source := bake_source(graph_generator)
		field = RiverGenerator.build_field(source, _planet.radius, sea_level_radius, height_range,
			_planet.definition.river_settings)
		if field.is_empty():
			push_warning("Planet: no salió ningún cauce; el terreno se queda sin ríos.")
			return false
		RiverField.save_to(field, path, key)
		print("[rivers] %d tramos horneados en %.1f s"
			% [int(field.get("segments", 0)), (Time.get_ticks_msec() - started) / 1000.0])

	# También en una carga de caché. La altura del agua es relativa al radio de referencia.
	if _planet.definition.river_settings.get("water_levels", false):
		field.sea_radius = sea_level_radius
	elif _planet.definition.river_settings.get("coastal_profile", false):
		field.sea_height = sea_level_radius - _planet.radius
	RiverField.index_channels(field)
	field.cache_key = key
	rivers = field
	return RiverGenerator.apply(graph_generator, field)


## Hornea (o recupera del caché) el campo de sendas y lo enchufa al grafo. Devuelve true si el grafo
## cambió y hay que recompilar. Se hornea sobre una copia con los ríos ya tallados (las sendas los
## cruzan por vados) y sin cuevas, como los ríos.
func setup_trails(graph_generator: VoxelGeneratorGraph) -> bool:
	var cfg := _planet.definition.trail_settings
	if cfg.is_empty() or not bool(cfg.get("enabled", true)):
		return false
	var height_range := float(cfg.get("height_range", _planet.definition.river_settings.get("height_range", 2000.0)))
	var sea_height := -_planet.water_radius if _planet.has_water else -height_range
	var key := _trail_cache_key(height_range)
	var path := "user://maps/%s_trails.bin" % (_planet.entity_id if _planet.entity_id != "" else "planet")
	var field := TrailField.load_from(path, key)
	if field.is_empty():
		var started := Time.get_ticks_msec()
		# Sin cuevas, como los ríos: con los túneles el relieve de las montañas salía
		# hundido y las sendas lo seguían.
		var source := bake_source(graph_generator)
		field = TrailGenerator.build_field(source, _planet.radius, sea_height, height_range, rivers, cfg)
		if field.is_empty():
			push_warning("Planet: no salió ninguna senda.")
			return false
		TrailField.save_to(field, path, key)
		var stats: Dictionary = field.get("stats", {})
		print("[trails] %d sendas (%d ramales, %d cruces), %.0f km, %d trozos en %d capas (%d sin capa libre) en %.1f s" % [
			int(stats.get("strokes", 0)), int(stats.get("spurs", 0)), int(stats.get("junctions", 0)),
			float(stats.get("km", 0.0)), int(field.pieces),
			int(field.layers), int(field.unresolved), (Time.get_ticks_msec() - started) / 1000.0])
	trails = field
	PlanetShaderParams.apply_trail_images(_planet, field)
	return TrailGenerator.apply(graph_generator, field, "terrain", cfg)


## Los poblados de la caché, con su aplanado metido en el grafo de [generator] (aún sin compilar).
## -1 si este planeta no tiene, 0 si no están en la caché (hay que trazarlos: trace_settlements) y 1
## si se cargaron (y el grafo cambió).
func load_settlements(generator: VoxelGeneratorGraph) -> int:
	var cfg := SettlementField.settings(_planet.definition.settlement_settings)
	if _planet.definition.settlement_settings.is_empty() or not bool(cfg.enabled) or trails.is_empty():
		return -1
	if SettlementField.load_templates().is_empty():
		return -1
	var field := SettlementField.load_from(_settlements_path(), _settlements_key())
	if field.is_empty():
		return 0
	_use_settlements(field, cfg)
	_apply_flatten(generator, field)
	return 1


## Traza los poblados de las puntas de las sendas con el suelo de [generator] (ya compilado), aplana su
## terreno en el grafo (recompilándolo) y los vuelve a trazar sobre él para que las casas se asienten
## en el suelo aplanado; los guarda en la caché.
func trace_settlements(generator: VoxelGeneratorGraph) -> void:
	var cfg := SettlementField.settings(_planet.definition.settlement_settings)
	var templates := SettlementField.load_templates()
	var started := Time.get_ticks_msec()
	var sea_radius := _planet.radius - _planet.water_radius if _planet.has_water else _planet.radius - 4096.0
	# Con el aplanado en el grafo se traza dos veces (ver SettlementField.replan): los campos de labor, que
	# leen mucho suelo, solo en la segunda.
	var two_passes := SettlementFlatten.present(generator)
	var field := SettlementField.build(generator, trails, _planet.radius, sea_radius, templates, cfg, rivers,
		_planet.climate.volcanic, not two_passes)
	var flat := _apply_flatten(generator, field)
	if flat:
		VoxelGraphTools.compile(generator)
	if flat or two_passes:
		field = SettlementField.replan(field, generator, trails, sea_radius, templates, cfg)
	SettlementField.save_to(field, _settlements_path(), _settlements_key())
	var stats: Dictionary = field.stats
	print("[settlements] %d poblados con %d construcciones (de %d puntas sueltas y %d sitios junto a la senda: %d sorteados, %d con llano, %d separados), %d aplanados, en %.1f s" % [
		int(stats.villages), int(stats.buildings), int(stats.ends), int(stats.roadside), int(stats.rolled),
		int(stats.usable), int(stats.picked), (field.get("flats", []) as Array).size(),
		(Time.get_ticks_msec() - started) / 1000.0])
	_use_settlements(field, cfg)


func _use_settlements(field: Dictionary, cfg: Dictionary) -> void:
	if (field.villages as Array).is_empty():
		return
	field.clear = SettlementField.clearance_image(field, float(cfg.clear_margin))
	if float(cfg.villager_distance) > 0.0:
		field.navs = _settlement_navs(field)
	settlements = field


## Los planos de paso de los poblados de [field] (SettlementNav), de su caché o hechos ahora. Van aparte de
## los poblados: así se pueden rehacer sin trazarlos otra vez.
func _settlement_navs(field: Dictionary) -> Array:
	var path := _settlements_path().replace("_settlements.bin", "_settlement_navs.bin")
	var key := "%s|nav%d" % [_settlements_key(), SettlementNav.VERSION]
	var navs := SettlementNav.load_from(path, key)
	if navs.size() == (field.villages as Array).size():
		return navs
	var started := Time.get_ticks_msec()
	var prefabs := {}
	for t in SettlementField.load_templates():
		for p: SettlementPrefab in t.all_prefabs():
			if p != null:
				prefabs[p.id] = p
	navs = SettlementNav.build_all(field, prefabs)
	SettlementNav.save_to(navs, path, key)
	print("[settlements] planos de paso de %d poblados en %.1f s" % [navs.size(), (Time.get_ticks_msec() - started) / 1000.0])
	return navs


## Mete en el grafo de [generator] el aplanado de los poblados de [field] (SettlementFlatten). true si
## el grafo lo lleva y algún poblado aplana (hay que compilar).
func _apply_flatten(generator: VoxelGeneratorGraph, field: Dictionary) -> bool:
	var imgs := SettlementFlatten.images(field)
	if imgs.is_empty():
		return false
	flatten_images = imgs
	return SettlementFlatten.apply(generator, imgs, _planet.radius)


## La copia sin cuevas ya sale compilada. Si no había cuevas, el grafo original todavía
## tiene cambios pendientes (relieve, ríos) y aún no está conectado al terreno.
func bake_source(generator: VoxelGeneratorGraph) -> VoxelGeneratorGraph:
	var source: VoxelGeneratorGraph = WorldMapBaker._ground_only_generator(generator)
	if source == generator:
		VoxelGraphTools.compile(source)
	return source


## Identifica la configuración con la que se horneó el campo. Incluye la huella del generador, así
## que tocar el grafo del terreno invalida el caché de los ríos por su cuenta.
func _river_cache_key(height_range: float) -> String:
	var parts := PackedStringArray([
		"v%d" % RiverField.FILE_VERSION,
		"r%.3f" % _planet.radius,
		"w%.3f" % _planet.water_radius,
		"h%.3f" % height_range,
		JSON.stringify(_planet.definition.river_settings),
		relief_fingerprint(),
	])
	return "|".join(parts).sha256_text()


## Como _river_cache_key: la huella del generador y la configuración de los ríos y de las sendas
## (sin lo que solo toca el grafo o el shader).
func _trail_cache_key(height_range: float) -> String:
	var parts := PackedStringArray([
		"v%d" % TrailField.FILE_VERSION,
		"rivers%d" % RiverField.FILE_VERSION,
		"r%.3f" % _planet.radius,
		"w%.3f" % _planet.water_radius,
		"h%.3f" % height_range,
		JSON.stringify(TrailGenerator.field_settings(_planet.definition.trail_settings)),
		JSON.stringify(_planet.definition.river_settings),
		relief_fingerprint(),
	])
	return "|".join(parts).sha256_text()


func _settlements_key() -> String:
	var height_range := float(_planet.definition.trail_settings.get("height_range",
		_planet.definition.river_settings.get("height_range", 2000.0)))
	return "|".join(PackedStringArray([
		"v%d" % SettlementField.FILE_VERSION,
		_trail_cache_key(height_range),
		JSON.stringify(_planet.definition.settlement_settings),
		SettlementField.signature(SettlementField.load_templates()),
	])).sha256_text()


func _settlements_path() -> String:
	return "user://maps/%s_settlements.bin" % (_planet.entity_id if _planet.entity_id != "" else "planet")


func relief_fingerprint() -> String:
	var key := PlanetRelief.resource_fingerprint(_planet.definition.terrain_generator_path)
	if not _planet.climate.volcanic.is_empty():
		key += "|cones-v3|" + JSON.stringify(_planet.definition.climate_settings.regions.volcanic)
	return key
