extends Node3D
class_name OceanSystem

## Sistema de océano de un planeta: monta el quadtree de agua (QuadTreeManager + mesh manager) y la
## niebla submarina (Underwater), propaga sus ajustes y muestra estadísticas opcionales.
## RiverWater usa el mismo recurso para recibir el reloj, el viento y la luz en el mismo fotograma.
const SURFACE_MATERIAL := preload("res://data/resources/WaterSphere_material.tres")

@onready var underwater: Underwater = $Underwater
@export_group("Underwater settings")
@export var sun_dir: Vector3

@export_group("Water settings")
@export var player: CharacterBody3D
@export var radius: float = 40000;
@export var sub_divisions: int = 32
@export var subdivision_factor: float = 2.0
@export var max_lod: int = 5
@export var atmosphere_height: float = 1000.0
@export var enable_wireframe: bool = false
@export var use_gpu_compute: bool = true
@export var camera: Camera3D
@export var debug: bool = false
@export var quadtree_material: Material
@export var wireframe_material: Material
@export var show_stats: bool = false
## Vista de depuración del campo de orilla; ver shore_debug_color en gerstner_waves.gdshaderinc.
## 0 = off | 1 = peso | 2 = fase | 3 = sentido contra la batimetría | 4 = relevo | 5 = amplitud
@export_range(0, 5) var shore_debug_mode: int = 0
@export_range(0, 8) var water_debug_mode: int = 0

@export_group("Debug")
## Marca roja sobre la superficie que calcula la CPU bajo el jugador. Sirve para separar tres fallos
## que se confunden entre sí cuando "el nado no va al unísono":
##   - la marca cabalga el agua visible  -> el sampler está bien; el problema es el umbral de nado
##     (swimming_offset, o dónde cae global_position en el cuerpo)
##   - la marca flota o se hunde de forma constante -> desacuerdo de radio base, no de oleaje
##   - la marca va en otra fase que las crestas -> la réplica CPU diverge del shader de verdad
@export var debug_water_marker: bool = false

var quadtree_manager: QuadTreeManager
var mesh_manager: QuadTreeMeshManager
var stats_label: Label
var current_water_time := 0.0
var planet: Planet
var _last_sun_dir := Vector3.INF
var _stats_accum := 0.0
var _waterline_sampler: WaterHeightSampler
var _dust: UnderwaterDust
var _spray: OceanSpray
var _hull_waves: HullWaves
## Mar de viento (OceanChop): las ondas se rehacen solo si cambia el eje del viento.
var _chop_wind := Vector3.INF
var _chop_modes := PackedVector4Array()
var _mesh_spacing_pushed := false
var _water_marker: MeshInstance3D
var _swim_marker: MeshInstance3D
## Mapa del planeta, que llega cuando termina de hornearse. Sin él la línea de flotación de CPU no
## vería ni la máscara de temporal ni las olas de orilla, y se separaría de la que dibuja el shader.
var world_map: PlanetWorldMap
## La cámara en una cueva bajo tierra firme (Planet.is_sea_blocked): ahí el mar no existe.
var _cave_view := false
## Hasta cuánto por encima del mar (m) se mira si la cámara está en una cueva: las galerías más
## hondas quedan a unos 130 m bajo la superficie, y más arriba el mar no se ve dentro de la cueva.
const CAVE_VIEW_REACH := 150.0

const STATS_INTERVAL := 0.25

func _ready() -> void:
	if debug:
		load_watersphere(null)

func load_watersphere(_planet: Planet):
	if !Engine.is_editor_hint():
		planet = _planet
		underwater.setup_underwater(quadtree_material as ShaderMaterial, radius)

	_setup_managers()
	_setup_ui()
	if !enable_wireframe:
		mesh_manager.default_material = quadtree_material
	else:
		mesh_manager.default_material = wireframe_material
	
	mesh_manager.compute_mode = (
		QuadTreeMeshManager.ComputeMode.GPU 
		if use_gpu_compute 
		else QuadTreeMeshManager.ComputeMode.CPU
	)
	_setup_dust()


## Polvo en suspensión bajo el agua. Lee la misma línea de flotación que la niebla, así
## que aparece exactamente donde la cámara se sumerge.
func _setup_dust() -> void:
	if Engine.is_editor_hint() or _dust != null:
		return
	_dust = UnderwaterDust.new()
	_dust.name = "UnderwaterDust"
	add_child(_dust)
	_dust.camera = camera
	_dust.water_material = mesh_manager.default_material as ShaderMaterial
	_dust.optics = underwater
	# Rociones de las crestas, las proas y lo que cae al agua.
	_spray = OceanSpray.new()
	_spray.name = "OceanSpray"
	add_child(_spray)
	_spray.setup(self)
	# Olas que levantan los barcos en la malla y anillos de los golpes de proa.
	_hull_waves = HullWaves.new()
	_hull_waves.name = "HullWaves"
	add_child(_hull_waves)
	_hull_waves.setup(self)


func _setup_managers():
	quadtree_manager = QuadTreeManager.new()
	mesh_manager = QuadTreeMeshManager.new()
	
	mesh_manager.sub_divisions = sub_divisions
	mesh_manager.atmosphere_height = atmosphere_height
	mesh_manager.player = player
	quadtree_manager.radius = radius
	quadtree_manager.max_lod = max_lod
	quadtree_manager.subdivision_factor = subdivision_factor
	quadtree_manager.player = player
	mesh_manager.radius = radius

	add_child(quadtree_manager)
	add_child(mesh_manager)
	
	mesh_manager.initialize(quadtree_manager)

func _setup_ui():
	if show_stats:
		var canvas_layer = CanvasLayer.new()
		add_child(canvas_layer)
		
		stats_label = Label.new()
		stats_label.position = Vector2(10, 10)
		stats_label.add_theme_font_size_override("font_size", 16)
		stats_label.add_theme_color_override("font_color", Color.WHITE)
		stats_label.add_theme_color_override("font_shadow_color", Color.BLACK)
		stats_label.add_theme_constant_override("shadow_offset_x", 2)
		stats_label.add_theme_constant_override("shadow_offset_y", 2)
		canvas_layer.add_child(stats_label)

func _process(delta):
	var _t0 := Time.get_ticks_usec()
	_process_step(delta)
	DebugStats.report_cost(&"agua:oceano", Time.get_ticks_usec() - _t0)


func _process_step(delta):
	# El sol se mueve en vivo (día/noche): leemos la dirección actual del planeta en lugar
	# del export, que solo se fijaba al cargar y dejaba el agua iluminada como de día siempre.
	# to_sun apunta HACIA el sol. La superficie niega sun_direction internamente (espera la
	# dirección de la luz saliente), el underwater no; por eso los alimentamos con signo opuesto.
	var to_sun := planet.sun_dir if planet else sun_dir

	if to_sun.distance_squared_to(_last_sun_dir) > 0.0000001:
		_last_sun_dir = to_sun
		if mesh_manager && mesh_manager.default_material:
			var mat = mesh_manager.default_material as ShaderMaterial
			mat.set_shader_parameter(&"sun_direction", -to_sun)
		if underwater:
			underwater.sun_direction = to_sun

	# Se mira cada frame, para poder cambiar de vista en vivo desde el inspector remoto, pero solo se
	# envía al cambiar: cada set_shader_parameter hace resubir los uniforms del material.
	if mesh_manager && mesh_manager.default_material:
		var water_mat := mesh_manager.default_material as ShaderMaterial
		if water_mat.get_shader_parameter(&"shore_debug_mode") != shore_debug_mode:
			water_mat.set_shader_parameter(&"shore_debug_mode", shore_debug_mode)
		if water_mat.get_shader_parameter(&"water_debug_mode") != water_debug_mode:
			water_mat.set_shader_parameter(&"water_debug_mode", water_debug_mode)
	_update_cave_view()
	_update_waterline()
	_update_chop()
	_update_water_marker()

	if show_stats and stats_label:
		_stats_accum += delta
		if _stats_accum >= STATS_INTERVAL:
			_stats_accum = 0.0
			_update_stats()

## Con la cámara en una cueva bajo tierra firme el mar no llega ahí (Planet.is_sea_blocked): la lámina
## no se dibuja sobre tierra firme (cave_view en water_shader, con el mapa del planeta), y ni la vista
## bajo el agua ni el polvo se encienden aunque la cámara quede por debajo del nivel del mar. Fuera
## de las cuevas no se toca nada: el mapa es grueso y recortaría el agua al pie de los acantilados.
func _update_cave_view() -> void:
	var cave := false
	var cam := camera if camera != null else get_viewport().get_camera_3d()
	if planet != null and planet.has_water and planet.voxel_terrain != null and cam != null:
		var r := cam.global_position.distance_to(planet.voxel_terrain.global_position)
		if r < planet.radius - planet.water_radius + CAVE_VIEW_REACH:
			cave = planet.is_sea_blocked(cam.global_position)
	if underwater != null:
		underwater.sea_blocked = cave
	if _dust != null:
		_dust.sea_blocked = cave
	if cave == _cave_view:
		return
	_cave_view = cave
	if mesh_manager != null and mesh_manager.default_material != null:
		(mesh_manager.default_material as ShaderMaterial).set_shader_parameter(&"cave_view", cave)


## Posa una marca sobre la superficie que calcula la CPU bajo el jugador, para poder comparar a ojo
## la réplica con la superficie que dibuja el shader. Ver debug_water_marker para leer el resultado.
func _update_water_marker() -> void:
	if not debug_water_marker:
		if _water_marker != null:
			_water_marker.visible = false
		if _swim_marker != null:
			_swim_marker.visible = false
		return
	if player == null or not is_instance_valid(player) or _waterline_sampler == null:
		return
	if _water_marker == null:
		var sphere := SphereMesh.new()
		sphere.radius = 0.25
		sphere.height = 0.5
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.15, 0.1)
		# Sin test de profundidad se ve también desde bajo el agua, que es justo cuando interesa.
		mat.no_depth_test = true
		sphere.material = mat
		_water_marker = MeshInstance3D.new()
		_water_marker.mesh = sphere
		_water_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# La interpolación de física está activada en el proyecto y recolocar esto desde _process
		# sin desactivarla mete un frame de retraso, justo el error que venimos a medir.
		_water_marker.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(_water_marker)
	_water_marker.visible = true

	if mesh_manager == null or mesh_manager.default_material == null:
		return
	var mat_w := mesh_manager.default_material as ShaderMaterial
	if mat_w == null:
		return
	var center: Vector3 = mat_w.get_shader_parameter(&"planet_center")
	var surface := _waterline_sampler.get_surface_at(
		player.global_position, WaterHeightSampler.get_water_time(mat_w), center)
	_water_marker.global_position = surface.point

	# Segunda marca: el UMBRAL de nado, no la superficie. Se lee del propio jugador, así que además
	# compara los dos samplers: si la azul no cuelga justo swimming_offset por debajo de la roja, es
	# que el sampler del jugador y el de aquí no están calculando la misma superficie.
	var swim_r: Variant = player.get("_water_surface_radius")
	var swim_off: Variant = player.get("swimming_offset")
	if swim_r == null or swim_off == null:
		return
	if _swim_marker == null:
		_swim_marker = _water_marker.duplicate() as MeshInstance3D
		var swim_mesh := (_swim_marker.mesh as SphereMesh).duplicate() as SphereMesh
		var swim_mat := (swim_mesh.material as StandardMaterial3D).duplicate() as StandardMaterial3D
		swim_mat.albedo_color = Color(0.2, 0.6, 1.0)
		swim_mesh.material = swim_mat
		_swim_marker.mesh = swim_mesh
		add_child(_swim_marker)
	_swim_marker.visible = true
	var up := (player.global_position - center).normalized()
	_swim_marker.global_position = center + up * (float(swim_r) - float(swim_off))


## Mar de viento y malla: las fases de las ondas cortas en la cámara (ver OceanChop) y, una vez, la
## separación entre vértices de la malla, con la que el shader decide qué olas puede desplazar.
func _update_chop() -> void:
	if mesh_manager == null or _waterline_sampler == null:
		return
	var mat := mesh_manager.default_material as ShaderMaterial
	var cam := camera if camera != null else get_viewport().get_camera_3d()
	if mat == null or cam == null:
		return
	if not _mesh_spacing_pushed:
		_mesh_spacing_pushed = true
		var divisions := float(maxi(sub_divisions, 1))
		# Cada cara del cubo mide 'radius' de lado (QuadTreeManager._create_root_quads).
		mat.set_shader_parameter(&"mesh_min_spacing", radius / pow(2.0, float(max_lod)) / divisions)
		# Un parche sin subdividir queda como poco a subdivision_factor veces su lado; sus vértices
		# lejanos, a casi el doble. Se toma un punto medio.
		mat.set_shader_parameter(&"mesh_spacing_rate", 1.0 / (divisions * maxf(subdivision_factor, 0.1) * 1.3))
	var wind := _waterline_sampler.wind_axis()
	if not wind.is_equal_approx(_chop_wind):
		_chop_wind = wind
		_chop_modes = OceanChop.waves(wind)
		mat.set_shader_parameter(&"chop_waves", _chop_modes)
		# Se releen como los guarda el material: OceanChop.state necesita los mismos números.
		var stored: Variant = mat.get_shader_parameter(&"chop_waves")
		if stored is PackedVector4Array:
			_chop_modes = stored
	var center: Vector3 = mat.get_shader_parameter(&"planet_center")
	var anchor := cam.global_position - center
	mat.set_shader_parameter(&"chop_anchor", anchor)
	mat.set_shader_parameter(&"chop_state", OceanChop.state(_chop_modes, anchor,
		WaterHeightSampler.get_water_time(mat), lerpf(0.8, 1.35, _waterline_sampler.get_sea_state())))


## Empuja el plano de la línea de flotación bajo la cámara. Antes lo calculaba el vertex shader del
## agua a partir de CAMERA_POSITION_WORLD: el mismo valor para todos los vértices, y cada uno pagaba
## tres evaluaciones completas de la superficie Gerstner. Aquí sale una vez por frame, y de paso la
## superficie y la niebla submarina reciben EL MISMO plano en vez de calcularlo cada una.
func _update_waterline() -> void:
	if mesh_manager == null or mesh_manager.default_material == null:
		return
	var mat := mesh_manager.default_material as ShaderMaterial
	var cam := camera if camera != null else get_viewport().get_camera_3d()
	if mat == null or cam == null:
		return

	if _waterline_sampler == null:
		_waterline_sampler = WaterHeightSampler.new()
		add_child(_waterline_sampler)
		# radius es el radio de agua autoritativo: leerlo del material daría 0.0 (el .tres) hasta que
		# el mesh manager lo reescribe por-frame, y el sampler lo cachea una sola vez en setup.
		_waterline_sampler.setup(mat, world_map, radius)
	# El mapa se hornea en un hilo y puede llegar después del primer frame.
	_waterline_sampler.world_map = world_map

	var center: Vector3 = mat.get_shader_parameter(&"planet_center")
	var to_cam := cam.global_position - center
	if underwater != null and planet != null:
		var river := RiverField.surface_at(planet.get_river_network(), to_cam)
		underwater.river_radius = river if to_cam.length() <= river + 0.1 else 0.0
		underwater.river_up = to_cam.normalized()
		if underwater.river_radius > 0.0:
			underwater.sea_blocked = false
	# Por encima de la ola más alta posible la ola no decide nada: basta el nivel del mar bajo la
	# cámara. El plano tiene que seguirla igualmente, porque uno viejo, por la curvatura, acaba
	# por encima de ella y la daría por sumergida.
	if radius > 0.0 and to_cam.length() > radius + _waterline_sampler.max_wave_height():
		var up := to_cam.normalized()
		mat.set_shader_parameter(&"waterline_point", center + up * radius)
		mat.set_shader_parameter(&"waterline_normal", up)
		return
	var surface := _waterline_sampler.get_surface_at(
		cam.global_position, WaterHeightSampler.get_water_time(mat), center)
	mat.set_shader_parameter(&"waterline_point", surface.point)
	mat.set_shader_parameter(&"waterline_normal", surface.normal)


func _update_stats():
	var stats = mesh_manager.get_statistics()
	var fps = Engine.get_frames_per_second()
	
	var text = "FPS: %d\n" % fps
	text += "Mode: %s\n" % stats.compute_mode
	text += "Active Quads: %d\n" % stats.active_quads
	text += "Total Vertices: %s\n" % _format_number(stats.total_vertices)
	text += "Total Triangles: %s" % _format_number(stats.total_triangles)
	
	stats_label.text = text

func _format_number(num: int) -> String:
	if num >= 1000000:
		return "%.2fM" % (num / 1000000.0)
	elif num >= 1000:
		return "%.1fK" % (num / 1000.0)
	else:
		return str(num)
