@tool
class_name GrassBands
extends RefCounted

## Las bandas de la hierba y del sotobosque: qué malla y qué material lleva cada una y a qué distancia releva a
## la siguiente.

## Las bandas de la hierba y el sotobosque: qué malla y qué material lleva cada una, y a qué distancia
## entra y sale.

const GrassGeometryLods = preload("res://scripts/planet/grass_geometry_lods.gd")

var _planet: Planet


func _init(planet: Planet) -> void:
	_planet = planet


## Las bandas del instancer son cajas anidadas que llegan todas hasta la cámara: la
## banda 2 genera matas a 5 m aunque solo se vean a partir de 64 m. Cada banda recibe
## su propio material para entrar cuando sale la anterior, sin duplicar densidad, y
## los bloques más allá de su último relevo no se dibujan.
## Las bandas empiezan en la malla que corresponde al final de su entrada.
## Con distancia a la caja, las de hierba y la de arbustos de alcance largo
## retiran la geometría sobrante después del morph. En los demás casos se
## conserva una sola malla por banda para evitar cambios de bloque costosos.
func build(lods: Array, cfg: Dictionary, lod_index: int, wind_speed: float,
		width_growth: float) -> Dictionary:
	var material: ShaderMaterial = lods[0].surface_get_material(0).duplicate()
	var limits: Dictionary = _limits(cfg, lod_index)
	material.set_shader_parameter("fade_in_start", limits.in_start)
	material.set_shader_parameter("fade_in_end", limits.in_end)
	material.set_shader_parameter("fade_start", limits.out_start)
	material.set_shader_parameter("fade_end", limits.out_end)
	var morph_start: Array = cfg.get("lod_morph_start_m", [])
	var morph_end: Array = cfg.get("lod_morph_end_m", [])
	var morph: bool = morph_start.size() == 3 and morph_end.size() == 3
	material.set_shader_parameter("lod_morph_enabled", morph)
	if cfg.get("single_band", false):
		material.set_shader_parameter("fade_width_only", true)
	if morph:
		material.set_shader_parameter("lod_morph_start", Vector3(morph_start[0], morph_start[1], morph_start[2]))
		material.set_shader_parameter("lod_morph_end", Vector3(morph_end[0], morph_end[1], morph_end[2]))
	if width_growth > 0.0:
		material.set_shader_parameter("lod_width_growth", width_growth)
		GrassGeometryLods.setup_meadow(material)
	# Cada material decide su suavizado de normales; no imponer el de la hierba
	# a las hojas y ramas del sotobosque. El shader conserva 0.25 por defecto.
	_planet.materials.add_vegetation(material, wind_speed)

	# Del centro del bloque a su esquina más lejana: una mata puede estar así de lejos
	# (o de cerca) de la distancia con la que el instancer elige la malla del bloque.
	var block: float = float(_planet.vegetation.block_size(lod_index))
	var reach: float = block * 0.866 + 2.0
	var hide_distance: float = limits.out_end + reach
	# Sin morph (configuración incompleta) los niveles cambian a distancias fijas.
	var lod_ends: Array = morph_end if morph else cfg.get("mesh_lod_distances_m", [24, 55, 100])
	var band_lod: int = 0
	while band_lod < 3 and float(lod_ends[band_lod]) <= limits.in_end:
		band_lod += 1
	var mesh: ArrayMesh = _band_mesh(lods[band_lod], material)
	# Con la distancia a la caja, el cambio de malla espera a que incluso
	# la mata más cercana termine el morph. Margen para el ajuste al SDF
	# y el tiempo que tarda el instancer en volver a revisar el bloque.
	var single_band := lod_index >= 2 and bool(cfg.get("single_band", false))
	if (width_growth > 0.0 or single_band) and morph and ClassDB.class_has_method(
			"VoxelInstanceLibraryMultiMeshItem", "set_mesh_lod_range_from_bounds"):
		var margin := 8.0 if single_band else 4.0 + lod_index
		var extent: float = limits.out_end + margin
		var meshes := [mesh]
		var steps := []
		for k in range(band_lod, 3):
			if float(morph_end[k]) >= limits.out_end:
				break
			steps.append((float(morph_end[k]) + margin) / extent)
			meshes.append(_band_mesh(lods[k + 1], material))
		# Cuatro ranuras obligatorias. Repetir la última malla hasta el corte.
		while steps.size() < 4:
			steps.append(1.0 - 0.001 * (3 - steps.size()))
			if meshes.size() < 4:
				meshes.append(meshes.back())
		return {"meshes": meshes, "ratios": steps, "range_from_bounds": extent}
	var view: float = _planet.vegetation.lod_view_distance(lod_index)
	var ratios: Array = []
	for k in 4:
		ratios.append(maxf(hide_distance / view, 0.004) - 0.001 * (3 - k))
	return {"meshes": [mesh, mesh, mesh, mesh], "ratios": ratios}


## Atlas común, material propio por banda y bioma. El recurso horneado no se modifica.
func build_patch(data: Dictionary, cfg: Dictionary, band: int, wind: float) -> Dictionary:
	var card: ArrayMesh = load(cfg.patch_mesh)
	var material: ShaderMaterial = card.surface_get_material(0).duplicate()
	var source: ShaderMaterial = data.effective_mesh.surface_get_material(0)
	for key in ["base_color", "tip_color", "ground_tint", "ground_tint_amount", "meadow_value",
			"base_occlusion", "wind_sheen", "transmission_strength"]:
		var value = source.get_shader_parameter(key)
		if value != null:
			material.set_shader_parameter(key, value)
	GrassGeometryLods.setup_meadow(material)
	var limits := _limits(cfg, band)
	material.set_shader_parameter("fade_in_start", limits.in_start)
	material.set_shader_parameter("fade_in_end", limits.in_end)
	material.set_shader_parameter("fade_start", limits.out_start)
	material.set_shader_parameter("fade_end", limits.out_end)
	material.set_shader_parameter("patch_width", 1.0 if band == 2 else 1.55)
	_planet.materials.add_vegetation(material, wind)
	var mesh := _band_mesh(card, material)
	var result := data.duplicate()
	result.lod_meshes = [mesh, mesh, mesh, mesh]
	result.effective_mesh = null
	result.impostor_fade_end = limits.out_end
	return result


func _band_mesh(original: ArrayMesh, material: Material) -> ArrayMesh:
	var mesh: ArrayMesh = original.duplicate()
	mesh.surface_set_material(0, material)
	return mesh


## Relevo de una banda: entra mientras sale la anterior. La banda 0 cede a la 1 en
## split_m; las demás terminan en max_distance_m o 8 m antes de su alcance. Medido con
## la cámara en distintos puntos de su bloque, la caja de la banda N cubre en todas
## direcciones al menos ese alcance (banda 1 ≥ 132 m, 2 ≥ 196 m, 3 ≥ 388 m).
func _limits(cfg: Dictionary, lod_index: int) -> Dictionary:
	var ends: Array = []
	var widths: Array = []
	for band in lod_index + 1:
		var end: float
		var width: float = float(cfg.get("fade_width_m", 24.0))
		if band == 0:
			end = float(cfg.get("split_m", 40.0))
			width = float(cfg.get("split_fade_m", 12.0))
		elif band == 1:
			end = _planet.vegetation.lod_view_distance(1) - 8.0
		elif band == 2 and cfg.has("patch_split_m"):
			end = minf(float(cfg.patch_split_m), _planet.vegetation.lod_view_distance(band) - 8.0)
		else:
			end = minf(float(cfg.get("max_distance_m", 320.0)), _planet.vegetation.lod_view_distance(band) - 8.0)
		ends.append(end)
		widths.append(minf(width, end - 1.0))
	var limits := {"in_start": 0.0, "in_end": 0.0,
		"out_start": maxf(ends[lod_index] - widths[lod_index], 1.0), "out_end": ends[lod_index]}
	if lod_index > 0 and not cfg.get("single_band", false):
		limits.in_start = maxf(ends[lod_index - 1] - widths[lod_index - 1], 1.0)
		limits.in_end = ends[lod_index - 1]
	return limits
