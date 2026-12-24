@tool
class_name Planet extends Node3D

## Nodo de un planeta: prepara su terreno de vóxeles y su shader de biomas con los datos del JSON
## (PlanetDefinition) y es la puerta de todo lo demás, que llevan sus componentes: la vegetación
## (PlanetVegetation), los ríos, sendas y poblados horneados (PlanetNetworks), las consultas al terreno
## (PlanetGround), los materiales que lo siguen (PlanetMaterials) y el viento de la hierba (GrassWind).

const LavaField = preload("res://scripts/planet/volcano/lava_field.gd")
const Volcano = preload("res://scripts/planet/volcano/volcano.gd")

## Microsegundos por fotograma para quitar la vegetación de los bloques de terreno descargados (solo con
## el módulo parcheado; ver _init).
const INSTANCER_EXIT_BUDGET_USEC := 1000

@export var definition: PlanetDefinition = PlanetDefinition.new()

@export_group("Terrain Settings")
@export var radius: float

@export var wind_direction : Vector3
## Velocidad física de referencia; los valores visuales de los shaders no son m/s.
@export var wind_speed_mps: float = 8.0

@export var shader_material: ShaderMaterial
@export var caustics_material: ShaderMaterial

@export var sun_dir: Vector3
@export var planet_position: Vector3
@export var voxel_terrain: VoxelLodTerrain
@export var voxel_instancer: VoxelInstancer
@export var sun : DirectionalLight3D
@export var has_water: bool
@export var water_radius: float
## Identificador del planeta, para nombrar el caché del campo de ríos.
@export var entity_id: String = ""

## Campo de frío del planeta, la réplica en CPU del de los shaders. Siempre existe; sin
## climate_settings está apagado (enabled = false).
var climate: ClimateField = ClimateField.new()

## Multiplicador global de viento sobre la vegetación, con rachas, controlado por el WeatherController.
## Llega a los shaders como el global wind_gain, no dentro del wind_speed de cada material.
var weather_wind_multiplier: float = 1.0
## Multiplicador físico del aire: permite navegar con buen tiempo y mar tranquila.
var weather_wind_speed_multiplier: float = 1.0

var vegetation: PlanetVegetation
var networks: PlanetNetworks
var ground: PlanetGround
var materials: PlanetMaterials
var grass_wind: GrassWind


func _init(_voxel_terrain: VoxelLodTerrain) -> void:
	voxel_terrain = _voxel_terrain
	voxel_instancer = VoxelInstancer.new()
	voxel_instancer.library = VoxelInstanceLibrary.new()
	voxel_instancer.up_mode = VoxelInstancer.UP_MODE_SPHERE
	voxel_terrain.add_child(voxel_instancer)
	# Módulo parcheado (~/godot-build, rama mejoras-landnam): quitar la vegetación de los bloques de terreno
	# que se descargan, repartido. Antes, todos en un fotograma: 4-16 ms con 100-300 bloques a la vez.
	if "block_exit_budget_microseconds" in voxel_instancer:
		voxel_instancer.set("block_exit_budget_microseconds", INSTANCER_EXIT_BUDGET_USEC)
	networks = PlanetNetworks.new(self)
	ground = PlanetGround.new(self)
	materials = PlanetMaterials.new(self)
	grass_wind = GrassWind.new(self)
	vegetation = PlanetVegetation.new(self)
	shader_material = ShaderMaterial.new()
	shader_material.shader = load("res://shaders/terrain/planet_biomes.gdshader")


func setup_shader_parameters() -> void:
	voxel_terrain.material = shader_material
	update_world_center()
	climate = ClimateField.new(definition.climate_settings, radius)
	if climate.enabled:
		climate.push_shader_globals()
	PlanetShaderParams.apply(self)


func setup_voxel_generator() -> void:
	vegetation.sea_relief = null
	# El generador se prepara ENTERO antes de colgarlo del terreno. Los ríos necesitan hornear el
	# relieve del propio generador para deducir por dónde corren, y si el terreno ya estuviera
	# mallando se vería el planeta rehacerse a medias.
	#
	# La copia tiene que ser DEEP_DUPLICATE_ALL, no duplicate(true): en Godot 4.6 duplicate(true)
	# equivale a DEEP_DUPLICATE_INTERNAL y NO copia las subfunciones que vienen de otro fichero, así
	# que el grafo preparado comparte river_carve.tres con la caché del ResourceLoader. Al aplicarle
	# RiverGenerator.apply, las imágenes horneadas se escriben en el recurso de DISCO: el editor lo
	# ve sucio, lo guarda, y river_carve.tres acabó pesando 173 MB en el repositorio.
	var prepared: VoxelGenerator
	if !definition.terrain_generator_path.is_empty():
		prepared = load(definition.terrain_generator_path).duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	else:
		prepared = voxel_terrain.generator.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)

	if not prepared is VoxelGeneratorGraph:
		voxel_terrain.generator = prepared
		return

	var graph_generator: VoxelGeneratorGraph = prepared

	var all_functions := VoxelGraphTools.functions(graph_generator)

	var needs_compile := false
	for fn in all_functions:
		if VoxelGraphTools.apply_radius(fn, radius):
			needs_compile = true

	# Relieve horneado del terreno v2 (si el grafo lo lleva). Antes que ríos, sendas y poblados, que se
	# hornean a partir del relieve ya definitivo.
	if PlanetRelief.setup(graph_generator, radius, entity_id if entity_id != "" else "planet", climate):
		vegetation.sea_relief = PlanetRelief.last_data.relief
		needs_compile = true

	if not definition.ore_settings.is_empty():
		OreField.apply(all_functions, definition.ore_settings, radius)
		needs_compile = true

	if networks.setup_rivers(graph_generator):
		needs_compile = true

	# Después de los ríos: las sendas se trazan sobre el relieve con los valles ya tallados.
	if networks.setup_trails(graph_generator):
		needs_compile = true

	# Los poblados de la caché aplanan su terreno en el grafo antes de compilar. Sin caché se trazan
	# después, sobre el suelo ya definitivo con los ríos y las sendas (trace_settlements).
	var settlements := networks.load_settlements(graph_generator)
	if settlements == 1:
		needs_compile = true

	if needs_compile:
		VoxelGraphTools.compile(graph_generator)

	if settlements == 0:
		networks.trace_settlements(graph_generator)

	# El mismo terreno sin cuevas, para medir la roca encima más allá del tope de la capa de
	# profundidad (get_rock_depth). La copia conserva las imágenes y aísla los ruidos.
	var bare := WorldMapBaker._ground_only_generator(graph_generator)
	ground.generator = bare if bare != graph_generator else null
	if ground.generator != null:
		# Sin recorte: un vóxel suelto muy por debajo de la superficie volvería con el SDF recortado.
		ground.generator.set_sdf_clip_threshold(1e9)

	voxel_terrain.generator = graph_generator

	if not definition.ore_settings.is_empty():
		voxel_terrain.set_meta("ore_drops", OreField.drop_table(definition.ore_settings))

	_setup_river_water()
	_setup_volcanoes()


func _setup_volcanoes() -> void:
	var previous := voxel_terrain.get_node_or_null("Volcanoes")
	if previous != null:
		previous.free()
	if shader_material == null:
		return
	if climate.volcanic.is_empty():
		shader_material.set_shader_parameter("cone_fraction", 0.0)
		return
	shader_material.set_shader_parameter("cone_fraction", PlanetRelief.CONE_FRACTION)
	shader_material.set_shader_parameter("lava_channels", LavaField.texture(climate.volcanic))
	var group := Node3D.new()
	group.name = "Volcanoes"
	voxel_terrain.add_child(group)
	for i in climate.volcanic.size():
		var volcano := Volcano.new()
		volcano.name = "Volcano%d" % (i + 1)
		volcano.build(self, climate.volcanic[i], climate.vents[i])
		group.add_child(volcano)


## Lámina de agua a la altura de cada cauce.
func _setup_river_water() -> void:
	if networks.rivers.is_empty() or voxel_terrain == null:
		return
	# Apagada con el tallado viejo (ríos a la cota del mar, que los llena el océano).
	if not bool(definition.river_settings.get("river_water", false)):
		return
	var water := voxel_terrain.get_node_or_null("RiverWater") as RiverWater
	if water == null:
		water = RiverWater.new()
		water.name = "RiverWater"
		voxel_terrain.add_child(water)
	water.build(networks.rivers, radius, radius - water_radius if has_water else 0.0,
		"user://maps/%s_river_water.bin" % (entity_id if entity_id != "" else "planet"))


func update_world_center() -> void:
	planet_position = voxel_terrain.get_parent().position


## Cada fotograma, desde PlanetLoader: lo que sigue al sol, al viento y a la cámara.
func update_frame() -> void:
	materials.update()
	grass_wind.advance()
	_offer_ground_frame()


## Ofrece la vertical de la cámara al marco de la proyección cenital del suelo (GroundFrame), que es
## global: de varios planetas manda el que tiene la cámara más cerca de su superficie.
func _offer_ground_frame() -> void:
	if voxel_terrain == null or not voxel_terrain.is_inside_tree():
		return
	var camera := voxel_terrain.get_viewport().get_camera_3d()
	if camera == null and Engine.is_editor_hint() and Engine.has_singleton(&"EditorInterface"):
		camera = Engine.get_singleton(&"EditorInterface").get_editor_viewport_3d(0).get_camera_3d()
	if camera == null:
		return
	var rel: Vector3 = camera.global_position - voxel_terrain.get_parent().global_position
	var dist := rel.length()
	if dist > 1.0:
		GroundFrame.offer(rel / dist, dist - radius)


# Lo que pide el resto del juego, sin saber qué componente lo lleva.


## Red de cauces horneada, o {} si este planeta no tiene rios. Trae la sopa de segmentos en
## coordenadas del mapa de hidrologia y su semianchura, que es lo que consume el audio del agua.
func get_river_network() -> Dictionary:
	return networks.rivers


## Sendas horneadas (TrailField: sus trazos e imágenes), o {} si este planeta no tiene.
func get_trail_network() -> Dictionary:
	return networks.trails


## Los poblados (SettlementField: el plano de cada uno), o {} si este planeta no tiene.
func get_settlements() -> Dictionary:
	return networks.settlements


## Huella del relieve, para las claves de lo que se hornea sobre él (ver PlanetNetworks).
func relief_fingerprint() -> String:
	return networks.relief_fingerprint()


## Metros de roca sobre un punto; ver PlanetGround.underground_depth.
func get_underground_depth(world_pos: Vector3) -> float:
	return ground.underground_depth(world_pos)


## Ver PlanetGround.underground_depth_generated.
func get_underground_depth_generated(world_pos: Vector3) -> float:
	return ground.underground_depth_generated(world_pos)


## Como el anterior, sin el tope de 64 m; ver PlanetGround.rock_depth.
func get_rock_depth(world_pos: Vector3) -> float:
	return ground.rock_depth(world_pos)


## Si el mar no llega a un punto (cuevas de tierra firme); ver PlanetGround.is_sea_blocked.
func is_sea_blocked(world_pos: Vector3) -> bool:
	return ground.is_sea_blocked(world_pos)


## SDF del terreno sin cuevas; ver PlanetGround.sdf.
func get_ground_sdf(world_pos: Vector3) -> float:
	return ground.sdf(world_pos)


## SDF del terreno generado, con cuevas; ver PlanetGround.generated_sdf.
func get_generated_sdf(world_pos: Vector3) -> float:
	return ground.generated_sdf(world_pos)


## Material de fuera de la vegetación que sigue al planeta; ver PlanetMaterials.register.
func register_planet_material(mat: ShaderMaterial) -> void:
	materials.register(mat)


func unregister_planet_material(mat: ShaderMaterial) -> void:
	materials.unregister(mat)


## La estela del jugador en la hierba; ver GrassWind.update_contact.
func update_grass_contact(dt: float, foot: Vector3) -> void:
	grass_wind.update_contact(dt, foot)
