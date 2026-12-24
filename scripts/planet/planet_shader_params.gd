@tool
class_name PlanetShaderParams
extends RefCounted

## Los parámetros de planet_biomes.gdshader que salen de la definición del planeta: texturas, mar, clima,
## menas y sendas. Se suben antes del primer mallado: cada bloque se queda con una copia del material.


static func apply(planet: Planet) -> void:
	var material := planet.shader_material
	planet.definition.apply_shader_parameters(material)

	material.set_shader_parameter("center", planet.planet_position)
	material.set_shader_parameter("radius", planet.radius)
	# Con esto el shader estima el vóxel de cada LOD para no leer profundidad bajo tierra en laderas
	# lejanas (ver UndergroundDepth y el vertex() del shader).
	material.set_shader_parameter("underground_lod_distance",
		minf(planet.voxel_terrain.lod_distance, planet.voxel_terrain.secondary_lod_distance))

	var means := PackedFloat32Array()
	means.resize(8)
	for i in mini(planet.definition.textures.size(), means.size()):
		means[i] = TerrainMaterialData.mean_luma(planet.definition.textures[i])
	material.set_shader_parameter("texture_mean_luma", means)
	material.set_shader_parameter("slope_mean_luma", TerrainMaterialData.mean_luma(planet.definition.slope_texture))
	material.set_shader_parameter("albedo_means_ready", true)

	# El uniform es un array fijo de MAX_TEXTURES (8): sin rellenar, las que falten valdrían 0 (negro).
	var albedo_adjust := planet.definition.texture_albedo_adjust.duplicate()
	while albedo_adjust.size() < 8:
		albedo_adjust.append(Vector4.ONE)
	material.set_shader_parameter("texture_albedo_adjust", albedo_adjust)

	material.set_shader_parameter("has_water", 1 if planet.has_water else 0)
	material.set_shader_parameter("water_radius", planet.radius - planet.water_radius)

	material.set_shader_parameter("climate_enabled", planet.climate.enabled)
	planet.climate.apply_regions(material)
	# Índices en "textures" de la nieve que pinta el frío y del hielo glaciar de las laderas.
	var climate_terrain: Dictionary = planet.definition.climate_settings.get("terrain", {})
	material.set_shader_parameter("snow_texture_index", int(climate_terrain.get("snow_texture", 2)))
	# Cuánto sigue cada textura a la pradera con las estaciones (índice en "textures": peso).
	var meadow := PackedFloat32Array()
	meadow.resize(8)
	var meadow_cfg: Dictionary = climate_terrain.get("meadow_textures", {})
	for key in meadow_cfg:
		meadow[int(key)] = float(meadow_cfg[key])
	material.set_shader_parameter("texture_meadow", meadow)
	material.set_shader_parameter("glacier_texture_index", int(climate_terrain.get("glacier_texture", -1)))
	# Vista de depuración de la nieve (ver planet_biomes.gdshader). Tiene que ir antes del primer
	# mallado: los bloques ya mallados guardan su copia del material y no ven cambios posteriores.
	if OS.get_cmdline_user_args().has("--debug-snow"):
		material.set_shader_parameter("debug_snow_view", 1)

	_apply_ores(planet)
	_apply_trails(planet)


## El material de las sendas en planet_biomes.gdshader: un índice de las texturas del terreno con su
## calibración ("albedo", como texture_albedo), el borde contra el suelo, hasta dónde las resuelve la
## malla y se dibujan de lejos, y cómo quedan en la nieve. Sin sendas, -1.
static func _apply_trails(planet: Planet) -> void:
	var material := planet.shader_material
	var cfg := planet.definition.trail_settings
	var index := int(cfg.get("texture_index", -1))
	if cfg.is_empty() or not bool(cfg.get("enabled", true)) or index < 0 or index >= planet.definition.textures.size():
		material.set_shader_parameter("trail_texture_index", -1)
		return
	material.set_shader_parameter("trail_texture_index", index)
	material.set_shader_parameter("trail_albedo_adjust", PlanetParser.parse_albedo_adjust(cfg.get("albedo", {})))
	material.set_shader_parameter("trail_fade_start", float(cfg.get("fade_start", 70.0)))
	material.set_shader_parameter("trail_fade_end", float(cfg.get("fade_end", 130.0)))
	material.set_shader_parameter("trail_edge_blend", float(cfg.get("edge_blend", 0.7)))
	material.set_shader_parameter("trail_edge_sharpness", float(cfg.get("edge_sharpness", 0.25)))
	material.set_shader_parameter("trail_far_max_distance", float(cfg.get("far_distance", 1500.0)))
	material.set_shader_parameter("trail_half_width", float(cfg.get("half_width", 1.2)))
	material.set_shader_parameter("trail_edge_softness", float(cfg.get("edge_softness", 0.35)))
	material.set_shader_parameter("trail_width_variation", float(cfg.get("width_variation", 0.3)))
	material.set_shader_parameter("trail_edge_noise_period", float(cfg.get("edge_noise_period", 30.0)))
	material.set_shader_parameter("trail_snow_clear", float(cfg.get("snow_clear", 0.5)))
	var tint: Array = cfg.get("snow_tint", [0.86, 0.84, 0.81])
	material.set_shader_parameter("trail_snow_tint", Color(float(tint[0]), float(tint[1]), float(tint[2])))


static func _apply_ores(planet: Planet) -> void:
	var material := planet.shader_material
	var ore_albedo: Array[Texture2D] = []
	var ore_normal: Array[Texture2D] = []
	var ore_roughness: Array[Texture2D] = []

	for ore in planet.definition.ore_settings:
		var albedo := load(ore.get("texture", "")) as Texture2D
		var nrm := load(ore.get("normal_texture", "")) as Texture2D
		var rough := load(ore.get("roughness_texture", "")) as Texture2D
		if albedo and nrm and rough:
			ore_albedo.append(albedo)
			ore_normal.append(nrm)
			ore_roughness.append(rough)
		else:
			push_warning("OreSettings: missing texture for ore '%s'" % ore.get("name", "?"))

	material.set_shader_parameter("ore_count", ore_albedo.size())
	if not ore_albedo.is_empty():
		material.set_shader_parameter("ore_albedo_textures", ore_albedo)
		material.set_shader_parameter("ore_normal_textures", ore_normal)
		material.set_shader_parameter("ore_roughness_textures", ore_roughness)


## Las sendas de lejos de planet_biomes.gdshader (trail_far.gdshaderinc): el juego de imágenes de los
## árboles del campo, subido como un Texture2DArray (U, V y D de cada capa seguidas; ~48 MB de
## vídeo), con lo que hace falta para leerlo. Antes de mallar: el material se copia por bloque.
static func apply_trail_images(planet: Planet, field: Dictionary) -> void:
	var material := planet.shader_material
	if material == null or int(material.get_shader_parameter("trail_texture_index")) < 0:
		return
	var group: Dictionary = field.trees
	var images: Array[Image] = []
	for layer: Dictionary in group.images:
		for c in ["u", "v", "d"]:
			images.append(layer[c])
	var array := Texture2DArray.new()
	if images.is_empty() or array.create_from_images(images) != OK:
		push_warning("[trails] no se pudieron subir las imágenes: sin sendas de lejos.")
		material.set_shader_parameter("trail_far_layers", 0)
		return
	material.set_shader_parameter("trail_far_images", array)
	material.set_shader_parameter("trail_far_layers", (group.images as Array).size())
	material.set_shader_parameter("trail_far_size", Vector2(images[0].get_size()))
	material.set_shader_parameter("trail_far_params",
		Vector4(float(group.rb), float(group.dmax), float(group.g0), float(group.g1)))
