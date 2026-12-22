extends Node

## Las cinco variantes comparten silueta. Guardamos el recorrido raíz–punta en
## gris para aplicar la paleta del bioma y la estación en tiempo de dibujo.
const Geometry = preload("res://scripts/planet/grass_geometry_lods.gd")
const SOURCE = preload("res://scenes/planet/planet_items/vegetation/grass/low_poly_grass.tscn")
const OUTPUT := "res://data/vegetation/grass_patch.res"


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("El horneado de hierba necesita un renderizador gráfico.")
		get_tree().quit(1)
		return
	_bake.call_deferred()


func _bake() -> void:
	var terrain := VoxelLodTerrain.new()
	add_child(terrain)
	var planet := Planet.new(terrain)
	var source := SOURCE.instantiate()
	var blades: ArrayMesh = Geometry.build(source.get_child(0).mesh)[2]
	source.free()
	var profile: ShaderMaterial = blades.surface_get_material(0).duplicate()
	profile.set_shader_parameter("base_color", Color.BLACK)
	profile.set_shader_parameter("tip_color", Color.WHITE)
	blades.surface_set_material(0, profile)
	var card := await VegetationBaker.new(planet).bake_grass_patch(blades, {
		"size_m": 1.55, "clump_count": 4, "clump_scale_jitter": 0.22,
		"tex_size": 256, "alpha_scissor": 0.42, "bake_ao": 0.0, "seed": 1337,
	})
	planet.free()
	terrain.free()
	if card == null:
		get_tree().quit(1)
		return
	var err := ResourceSaver.save(card, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	print("BAKED ", OUTPUT, " ", card.get_aabb(), " ", error_string(err))
	await get_tree().process_frame
	get_tree().quit(err)
