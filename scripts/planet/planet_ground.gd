@tool
class_name PlanetGround
extends RefCounted

## Consultas al terreno generado de un planeta: la roca que hay encima de un punto, la superficie sin
## cuevas y si el mar llega. Cada una le pide un vóxel al generador o al terreno cargado.

## Roca (m, SDF del terreno sin cuevas) que tiene que haber encima de un punto, y lo que la superficie
## de encima tiene que quedar sobre el mar, para que el mar no llegue ahí (is_sea_blocked).
const SEA_BLOCK_ROOF := 4.0
const SEA_BLOCK_LAND := 1.0
## Celda (m) de la caché de is_sea_blocked, y cuántas guarda antes de vaciarse.
const _SEA_BLOCK_CELL := 2.0
const _SEA_BLOCK_KEEP := 20000

## El generador sin cuevas, con el SDF sin recortar (ver sdf); null si el terreno no es un grafo con cuevas.
var generator: VoxelGeneratorGraph = null

var _planet: Planet
var _sea_block_cache: Dictionary = {}
## VoxelTool propio de underground_depth: cambia de canal en cada lectura y no debe pisar el de nadie.
var _depth_tool: VoxelTool = null
## Vóxeles sueltos pedidos a los generadores (underground_depth_generated, sdf y generated_sdf).
var _depth_buffer: VoxelBuffer = null
var _ground_buffer: VoxelBuffer = null
var _generated_buffer: VoxelBuffer = null


func _init(planet: Planet) -> void:
	_planet = planet


## Metros de roca sobre `world_pos` contra la superficie sin cuevas (ver UndergroundDepth): 0 al aire
## libre, en valles y cumbres incluidos; -1 si el terreno de ahí no está cargado a LOD 0.
func underground_depth(world_pos: Vector3) -> float:
	if _planet.voxel_terrain == null:
		return -1.0
	if _depth_tool == null:
		_depth_tool = _planet.voxel_terrain.get_voxel_tool()
	return UndergroundDepth.at(_planet.voxel_terrain, _depth_tool, world_pos)


## Como underground_depth, pero si el vóxel cargado no trae la capa (da 0) se la pide al generador
## en ese punto: lo generado y sin editar no se guarda entero en memoria, y al leerlo solo vuelve la
## forma (el SDF), sin las capas; la malla sí las lleva (por eso las cuevas se ven oscuras). Un vóxel
## del grafo cada vez: para consultas sueltas (WraithDirector), no para cada fotograma.
func underground_depth_generated(world_pos: Vector3) -> float:
	var depth := underground_depth(world_pos)
	if depth != 0.0 or _planet.voxel_terrain == null or _planet.voxel_terrain.generator == null:
		return depth
	if _depth_buffer == null:
		_depth_buffer = VoxelBuffer.new()
		_depth_buffer.set_channel_depth(VoxelBuffer.CHANNEL_INDICES, VoxelBuffer.DEPTH_16_BIT)
		_depth_buffer.set_channel_depth(VoxelBuffer.CHANNEL_WEIGHTS, VoxelBuffer.DEPTH_16_BIT)
		_depth_buffer.create(1, 1, 1)
	var origin := Vector3i(_planet.voxel_terrain.to_local(world_pos).round())
	_planet.voxel_terrain.generator.generate_block(_depth_buffer, origin, 0)
	return UndergroundDepth.decode(_depth_buffer.get_voxel(0, 0, 0, VoxelBuffer.CHANNEL_INDICES),
		_depth_buffer.get_voxel(0, 0, 0, VoxelBuffer.CHANNEL_WEIGHTS))


## Metros de roca sobre [world_pos], como underground_depth_generated pero sin su tope
## (UndergroundDepth.RANGE, 64 m): más abajo se le pide el SDF al generador sin cuevas, que es lo
## que mide la capa (la superficie sin cuevas y con los ríos ya tallados). Para consultas sueltas (el
## pico, CaveGuardian), no para cada fotograma. -1 si no se sabe.
func rock_depth(world_pos: Vector3) -> float:
	var depth := underground_depth_generated(world_pos)
	if depth < UndergroundDepth.RANGE * 0.85 and depth >= 0.0:
		return depth
	var deep := sdf(world_pos)
	if is_nan(deep):
		return depth
	return maxf(0.0, -deep)


## Si el mar NO llega a [world_pos], esté por encima o por debajo de su nivel: dentro de la roca de tierra
## firme (una cueva, un hoyo cavado), con SEA_BLOCK_ROOF m de roca encima y la superficie de encima
## a SEA_BLOCK_LAND m o más sobre el mar. El mar es una esfera en todo el planeta: sin esto, un
## quinto de las galerías del nivel 1 y casi la mitad del nivel 2 (las de tierras bajas) se llenaban
## de agua a nado. Bajo el fondo del mar (superficie por debajo del mar) siguen inundadas. Mide con
## el terreno sin cuevas (sdf), un vóxel del generador por celda de _SEA_BLOCK_CELL m: el
## resultado se guarda, así que se puede preguntar cada fotograma. Lo usan el nado, el oxígeno, el
## sonido y la vista bajo el agua, la lámina del mar (OceanSystem) y la IA.
func is_sea_blocked(world_pos: Vector3) -> bool:
	if not _planet.has_water or _planet.voxel_terrain == null or generator == null:
		return false
	var local := _planet.voxel_terrain.to_local(world_pos)
	var key := Vector3i((local / _SEA_BLOCK_CELL).floor())
	var known: Variant = _sea_block_cache.get(key)
	if known != null:
		return known
	var depth := sdf(world_pos)
	var blocked := not is_nan(depth) and depth <= -SEA_BLOCK_ROOF \
		and local.length() - depth >= _planet.radius - _planet.water_radius + SEA_BLOCK_LAND
	if _sea_block_cache.size() >= _SEA_BLOCK_KEEP:
		_sea_block_cache.clear()
	_sea_block_cache[key] = blocked
	return blocked


## SDF del terreno sin cuevas en [world_pos] (m; negativo bajo la superficie), o NAN si no hay
## generador de grafo.
func sdf(world_pos: Vector3) -> float:
	if generator == null or _planet.voxel_terrain == null:
		return NAN
	if _ground_buffer == null:
		_ground_buffer = VoxelBuffer.new()
		_ground_buffer.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
		_ground_buffer.create(1, 1, 1)
	var origin := Vector3i(_planet.voxel_terrain.to_local(world_pos).round())
	generator.generate_block(_ground_buffer, origin, 0)
	return _ground_buffer.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF)


## SDF de lo que genera el terreno en [world_pos] (m; negativo dentro de la roca): con las cuevas y los
## techos que les ponen los poblados y las sendas, sin lo cavado ni lo construido. NAN sin generador. Un
## vóxel del generador entero: para consultas sueltas (CaveMouthGoblins mira si una boca está abierta).
func generated_sdf(world_pos: Vector3) -> float:
	if _planet.voxel_terrain == null or _planet.voxel_terrain.generator == null:
		return NAN
	if _generated_buffer == null:
		_generated_buffer = VoxelBuffer.new()
		_generated_buffer.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
		_generated_buffer.create(1, 1, 1)
	var origin := Vector3i(_planet.voxel_terrain.to_local(world_pos).round())
	_planet.voxel_terrain.generator.generate_block(_generated_buffer, origin, 0)
	return _generated_buffer.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF)
