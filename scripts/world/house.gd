class_name House
extends Node3D

## Una casa: la obra de piedra seca y paja de HouseDesign (BlueprintSite), de cualquiera de sus formas, y
## lo que no son bloques. Al acabarse la obra (o al colocarla construyendo gratis):
## - en cada hogar arde una hoguera de verdad (Campfire, con hearth: no se desmonta): se le echa leña,
##   asa, da luz y calor como cualquiera. Dentro de la casa, su calor llega a toda la sala
##   (SurvivalNeeds, contains);
## - encendida, su chimenea echa humo por arriba (en la casa redonda, por la punta del tejado), hacia
##   donde sopla el viento;
## - en la torre de la iglesia cuelga la campana (TowerBell), que se tañe con E y llama a los colonos,
##   que se sientan en los bancos de la nave (uno ChurchSeat por sitio; los bancos chocan solo con el
##   jugador, PhysicsLayers.FURNITURE);
## - los remates que se ven en las casas de verdad: un tronco curtido a lo largo de las cumbreras, lajas
##   de piedra por las limatesas, un pináculo en la punta de los tejados que acaban en una (en la torre de
##   la iglesia, una cruz), una corona de
##   piedras en cada chimenea, los flecos de paja del alero, los marcos hondos de madera de las ventanas,
##   el marco y el escalón de la puerta y la viga de la campana. Salen de los bloques que siguen en pie
##   (se rehacen si la grid cambia), así que quitar la cumbrera con el martillo quita su tronco y tapar
##   una ventana quita su marco.
##
## El marco del nodo es el de la grid de la casa: la esquina de fuera, abajo, con Y en la vertical. Su
## grid (grid_id) cuenta siempre como apoyada en el suelo (anchors), como el brocal de un pozo. Sin la
## grid (desmontada la obra o quitados todos sus bloques) la casa se va, y sus hogueras quedan como
## hogueras sueltas. Se guarda como un objeto más del planeta; las hogueras, cada una por su lado. Ver
## docs/houses.md.

const GROUP := &"house"
const SCENE := "res://scenes/world/house.tscn"
const CAMPFIRE_SCENE := "res://scenes/world/campfire.tscn"
## Cada cuánto se mira si la obra está acabada, sus hogueras y lo que se ve (s).
const CHECK := 1.0
## Sin su grid, la casa se va: pasados ORPHAN_GRACE s desde que aparece (lo cargado tarda) y con la
## cámara a menos de ORPHAN_REACH m.
const ORPHAN_GRACE := 10.0
const ORPHAN_REACH := 120.0
## Una hoguera a menos de esto (m) del sitio de un hogar es la suya.
const HEARTH_MATCH := 0.45
## El humo de cada chimenea: cuántas bocanadas a la vez, lo que duran (s) y cómo sube (m/s) y se lo
## lleva el viento (m/s²).
const SMOKE_AMOUNT := 32
const SMOKE_LIFETIME := 7.0
const SMOKE_RISE := Vector2(0.55, 0.95)
const SMOKE_WIND := 0.35
const SMOKE_COLOR := Color(0.42, 0.41, 0.4)
## Los remates: radio del tronco de la cumbrera y lo que asoma por encima de la paja; lajas de las
## limatesas (largo, grueso, ancho; cada cuánto, m; lo que se levantan sobre la paja); corona de las
## chimeneas (lado y alto, m); el pináculo (alto, m) y la viga de la campana (alto y fondo, m).
const LOG_RADIUS := 0.17
const LOG_LIFT := 0.1
const SLAB_SIZE := Vector3(0.5, 0.1, 0.38)
const SLAB_STEP := Vector2(0.42, 0.85)
const SLAB_LIFT := 0.07
const CROWN_SIZE := Vector2(1.3, 0.26)
const FINIAL_HEIGHT := 0.9
## La cruz de la torre de la iglesia (m): alto, ancho del travesaño y radio de los palos.
const CROSS_SIZE := Vector3(1.6, 0.85, 0.07)
const BEAM_SIZE := Vector2(0.26, 0.3)
## Los flecos del alero: lo que cuelgan por debajo del canto de la paja y lo que suben por él (m).
const FRINGE_DROP := 0.26
const FRINGE_RISE := 0.2
## El marco de las ventanas (m): grueso de las jambas, el dintel y la peana; su fondo y lo que queda
## metido desde la cara de fuera.
const WINDOW_FRAME := Vector3(0.27, 0.22, 0.25)
const WINDOW_DEPTH := 0.2
const WINDOW_INSET := 0.06
## El marco de la puerta (m): ancho y fondo de las jambas y el dintel, que van por fuera del muro.
const DOOR_FRAME := Vector2(0.2, 0.13)
## El escalón de tablas delante de la puerta (m): fondo y grueso, y lo que sobra por cada lado.
const STEP_SIZE := Vector2(0.5, 0.15)
const STEP_SPARE := 0.18
const FRINGE_SHADER := preload("res://shaders/building/straw_fringe.gdshader")
const STRAW_ALBEDO := preload("res://textures/build_materials/straw/straw_albedo.png")

## Las grids de casa: no se derrumban (PlanetGrid.compute_anchor_cells).
static var _anchored := {}
## El fotograma en que una casa de poblado hizo su primera mirada: una por fotograma (los remates cuestan
## de 4 a 15 ms, y un poblado levanta decenas de casas).
static var _village_turn := -1
static var _smoke_mesh: QuadMesh
static var _fringe_material: ShaderMaterial

## Las medidas (HouseDesign).
var design := {}
var grid_id := "":
	set(value):
		if grid_id != "" and _anchored.get(grid_id) == self:
			_anchored.erase(grid_id)
		grid_id = value
		if grid_id != "" and is_inside_tree():
			_anchored[grid_id] = self

var entity_id := ""
var save_category := "planet"
var discard_on_load := true

## La casa de un poblado (SettlementManager, create_village): no se guarda (sale del plano), y sus hogares
## son lumbres de decorado (SettlementFire) que arden de VILLAGE_LIT.x a VILLAGE_LIT.y según la hora del
## sitio ([village_hour]); sin [village_fires] (la herrería, con su fragua), ni lumbre ni humo. Al pasar a
## la partida (adopt) es una casa como las demás.
var village := false
var village_hour := Callable()
## Si hace frío en el poblado (Callable -> bool, SettlementManager): arden también de día.
var village_cold := Callable()
var village_fires := true

## Si la obra está acabada (lo que vio la última mirada).
var built := false
## La hoguera de cada hogar (null si aún no la hay).
var _fires: Array = []
var _smoke: Array[GPUParticles3D] = []
var _bell: TowerBell
## Los bancos de la iglesia: su choque y un asiento por sitio.
var _pews: StaticBody3D
var _seats: Array[ChurchSeat] = []
var _decor: MeshInstance3D
var _decor_version := -1
## Las SurfaceTool de los remates que han recibido algo (las vacías no se pegan a la malla).
var _filled := {}
var _check_left := 0.0
var _orphan_left := ORPHAN_GRACE


## Las horas en que arden los hogares de las casas de los poblados (de una a la otra, pasando la noche).
const VILLAGE_LIT := Vector2(17.0, 8.0)


## La casa de un poblado (sin guardar): como create, con la hora del sitio [hour] (Callable -> float) y,
## con [fires], sus lumbres.
static func create_village(planet: Node3D, placement: Transform3D, house_design: Dictionary, grid: String,
		hour: Callable, fires := true) -> House:
	var house := (load(SCENE) as PackedScene).instantiate() as House
	house.design = HouseDesign.normalize(house_design)
	house.village = true
	house.village_hour = hour
	house.village_fires = fires
	planet.add_child(house)
	house.global_transform = placement
	house.grid_id = grid
	return house


## La lumbre encendida de la casa de un poblado más cercana a [at] (mundo), o null.
func village_fire(at: Vector3) -> SettlementFire:
	var best: SettlementFire
	for fire: Variant in _fires:
		if is_instance_valid(fire) and fire is SettlementFire and (fire as SettlementFire).lit and (best == null
				or (fire as SettlementFire).global_position.distance_to(at) < best.global_position.distance_to(at)):
			best = fire
	return best


## La casa del poblado pasa a ser de la partida (el jugador la ha tocado): se guarda y sus hogares son
## hogueras de verdad.
func adopt() -> void:
	if not village:
		return
	_release_fires()
	village = false
	village_fires = true
	add_to_group(GameManager.SAVEABLE_GROUP)


## Una casa nueva en [planet] con el marco de su grid en [placement] (mundo) y las medidas [house_design]
## (HouseDesign). [grid]: la de la obra.
static func create(planet: Node3D, placement: Transform3D, house_design: Dictionary, grid: String) -> House:
	var house := (load(SCENE) as PackedScene).instantiate() as House
	house.design = HouseDesign.normalize(house_design)
	planet.add_child(house)
	house.global_transform = placement
	house.grid_id = grid
	return house


## Si la grid [id] es la de una casa: cuenta como apoyada en el suelo.
static func anchors(id: String) -> bool:
	var house: Variant = _anchored.get(id)
	return house != null and is_instance_valid(house)


## La casa en cuyo interior está [world_pos], o null.
static func containing(tree: SceneTree, world_pos: Vector3) -> House:
	for node in tree.get_nodes_in_group(GROUP):
		var house := node as House
		if house != null and house.built and house.contains(world_pos):
			return house
	return null


func _ready() -> void:
	add_to_group(GROUP)
	if not village:
		add_to_group(GameManager.SAVEABLE_GROUP)
	if entity_id == "":
		entity_id = "house_%d_%d" % [Time.get_unix_time_from_system(), randi()]
	_decor = MeshInstance3D.new()
	_decor.name = "Decor"
	add_child(_decor)


func _enter_tree() -> void:
	if grid_id != "":
		_anchored[grid_id] = self


func _exit_tree() -> void:
	if _anchored.get(grid_id) == self:
		_anchored.erase(grid_id)


func _process(delta: float) -> void:
	_orphan_left -= delta
	_check_left -= delta
	if _check_left > 0.0 or design.is_empty():
		return
	if village and _decor_version < 0:
		var frame := Engine.get_process_frames()
		if _village_turn == frame:
			return
		_village_turn = frame
	_check_left = CHECK
	var grid := GridManager.get_grid(grid_id) if grid_id != "" else null
	var has_blocks := grid != null and grid.get_block_count() > 0
	var site := _has_site()
	if not has_blocks and not site:
		if _orphan_left <= 0.0:
			var camera := get_viewport().get_camera_3d()
			if camera != null and camera.global_position.distance_to(global_position) <= ORPHAN_REACH:
				_release_fires()
				queue_free()
		return
	built = has_blocks and not site
	_ensure_bell()
	_ensure_pews()
	if built:
		_ensure_fires()
		if grid.edit_version != _decor_version:
			_decor_version = grid.edit_version
			_rebuild_decor(grid)
	elif _decor.mesh != null:
		_decor.mesh = null
		_decor_version = -1
	_update_smoke(grid)


## Si [world_pos] cae dentro de los muros (sobre su planta), del suelo a la punta del tejado.
func contains(world_pos: Vector3) -> bool:
	return HouseDesign.holds(design, global_transform.affine_inverse() * world_pos)


## La hoguera del hogar [i], si la hay (en un poblado, null: son lumbres de decorado).
func fire(i: int) -> Campfire:
	if i < 0 or i >= _fires.size() or not is_instance_valid(_fires[i]):
		return null
	return _fires[i] as Campfire


## Si arde el hogar [i] (la hoguera o, en un poblado, su lumbre).
func _burning(i: int) -> bool:
	if i < 0 or i >= _fires.size() or not is_instance_valid(_fires[i]):
		return false
	var node: Object = _fires[i]
	if node is Campfire:
		return (node as Campfire).lit
	return node is SettlementFire and (node as SettlementFire).lit


func _has_site() -> bool:
	for node in get_tree().get_nodes_in_group(BlueprintSite.GROUP):
		var site := node as BlueprintSite
		if site != null and site.raises(grid_id):
			return true
	return false


# --- Hogares ---------------------------------------------------------------------------------------

## Una hoguera en cada hogar: la que ya esté ahí (cargada con la partida) o una nueva. Si se quitó el
## hogar (el suelo bajo él), no se pone.
func _ensure_fires() -> void:
	if village:
		_ensure_village_fires()
		return
	var count := HouseDesign.hearth_count(design)
	_fires.resize(count)
	var grid := GridManager.get_grid(grid_id)
	for i in count:
		if is_instance_valid(_fires[i]) and not (_fires[i] as Node).is_queued_for_deletion():
			continue
		_fires[i] = null
		var spot := global_transform * HouseDesign.hearth(design, i)
		var found := Campfire.nearest(get_tree(), spot, HEARTH_MATCH)
		if found == null:
			var under := Vector3i((HouseDesign.hearth(design, i) / HouseDesign.CELL).floor()) + Vector3i.DOWN
			if grid == null or not grid.has_block(under):
				continue
			found = (load(CAMPFIRE_SCENE) as PackedScene).instantiate() as Campfire
			get_parent().add_child(found)
			found.global_transform = Transform3D(global_basis, spot)
		found.hearth = true
		_fires[i] = found
	# Una hoguera de hogar dentro de la casa que no está en ninguno (la casa se rehízo con sus hogares en
	# otro sitio) queda como hoguera suelta: si no, no se podría desmontar nunca.
	for node in get_tree().get_nodes_in_group(Campfire.GROUP):
		var stray := node as Campfire
		if stray != null and stray.hearth and stray not in _fires and contains(stray.global_position):
			stray.hearth = false


## Sin casa, sus hogueras quedan como hogueras sueltas: se pueden desmontar. (Las lumbres de un poblado
## se van con ella.)
func _release_fires() -> void:
	for node in _fires:
		if not is_instance_valid(node):
			continue
		if node is Campfire:
			(node as Campfire).hearth = false
		else:
			(node as Node).queue_free()
	_fires.clear()


## Las lumbres de la casa de un poblado: una en cada hogar que siga en pie, encendidas a su hora.
func _ensure_village_fires() -> void:
	var count := HouseDesign.hearth_count(design) if village_fires else 0
	_fires.resize(count)
	var grid := GridManager.get_grid(grid_id)
	var h: float = village_hour.call() if village_hour.is_valid() else 12.0
	var lit := not is_nan(h) and (h >= VILLAGE_LIT.x or h < VILLAGE_LIT.y) \
		or village_cold.is_valid() and bool(village_cold.call())
	for i in count:
		if not is_instance_valid(_fires[i]):
			_fires[i] = null
			var under := Vector3i((HouseDesign.hearth(design, i) / HouseDesign.CELL).floor()) + Vector3i.DOWN
			if grid == null or not grid.has_block(under):
				continue
			var flame := SettlementFire.new()
			flame.name = "Hearth%d" % i
			add_child(flame)
			flame.position = HouseDesign.hearth(design, i)
			_fires[i] = flame
		(_fires[i] as SettlementFire).set_lit(lit)


# --- La campana ----------------------------------------------------------------------------------

## La campana del campanario acabado: colgada de su viga, con la soga hasta la planta baja.
func _ensure_bell() -> void:
	var want := built and str(design.get("shape", "")) == "bell"
	if want and (_bell == null or not is_instance_valid(_bell)):
		_bell = TowerBell.new()
		add_child(_bell)
		var pivot := HouseDesign.bell_pivot(design)
		_bell.position = pivot
		_bell.setup(self, pivot.y - (1.0 + HouseDesign.ROPE_LOW) * HouseDesign.CELL)
	elif not want and _bell != null:
		if is_instance_valid(_bell):
			_bell.queue_free()
		_bell = null


## Los bancos de la iglesia acabada: el choque (solo con el jugador) y los asientos.
func _ensure_pews() -> void:
	var want := built and str(design.get("shape", "")) == "bell"
	if want and (_pews == null or not is_instance_valid(_pews)):
		_pews = StaticBody3D.new()
		_pews.name = "Pews"
		_pews.collision_layer = PhysicsLayers.FURNITURE
		_pews.collision_mask = 0
		for box in HouseDesign.pew_boxes(design):
			var shape := CollisionShape3D.new()
			var cube := BoxShape3D.new()
			cube.size = box.size
			shape.shape = cube
			shape.position = box.get_center()
			_pews.add_child(shape)
		add_child(_pews)
		_seats.clear()
		var i := 0
		for at in HouseDesign.pew_seats(design):
			var seat := ChurchSeat.new()
			seat.name = "Seat%d" % i
			seat.entity_id = "%s_seat_%d" % [entity_id, i]
			seat.transform = at
			seat.aisle = HouseDesign.pew_aisle(design, at)
			add_child(seat)
			_seats.append(seat)
			i += 1
	elif not want and _pews != null:
		if is_instance_valid(_pews):
			_pews.queue_free()
		_pews = null
		for seat in _seats:
			if is_instance_valid(seat):
				seat.queue_free()
		_seats.clear()


## Los asientos de los bancos de la iglesia acabada, de delante atrás (vacío si no es una iglesia).
func church_seats() -> Array[ChurchSeat]:
	var out: Array[ChurchSeat] = []
	for seat in _seats:
		if is_instance_valid(seat) and not seat.is_queued_for_deletion():
			out.append(seat)
	return out


## La campana, si la tiene (el campanario acabado).
func bell() -> TowerBell:
	return _bell if _bell != null and is_instance_valid(_bell) else null


# --- Humo ------------------------------------------------------------------------------------------

## Humo por la boca de cada chimenea con su hoguera encendida y el cañón en pie.
func _update_smoke(grid: GridBase) -> void:
	var count := HouseDesign.hearth_count(design)
	while _smoke.size() < count:
		var emitter := _make_smoke()
		add_child(emitter)
		emitter.position = HouseDesign.chimney_mouth(design, _smoke.size())
		_smoke.append(emitter)
	var wind := _wind()
	for i in _smoke.size():
		var top := Vector3i((HouseDesign.chimney_mouth(design, i) / HouseDesign.CELL).floor()) + Vector3i.DOWN
		var lit := built and i < count and _burning(i) and grid != null and grid.has_block(top)
		var emitter := _smoke[i]
		if emitter.emitting != lit:
			emitter.emitting = lit
		(emitter.process_material as ParticleProcessMaterial).gravity = Vector3(0.0, 0.12, 0.0) + wind


## Hacia dónde empuja el viento el humo, en el marco de la casa.
func _wind() -> Vector3:
	var body := get_parent()
	var info := body.get("planet") as Planet if body != null else null
	if info == null or info.wind_direction.length_squared() < 1e-6:
		return Vector3(SMOKE_WIND, 0.0, 0.0)
	var local := global_basis.inverse() * info.wind_direction
	local.y = 0.0
	return local.normalized() * SMOKE_WIND if local.length_squared() > 1e-6 else Vector3.ZERO


func _make_smoke() -> GPUParticles3D:
	var node := GPUParticles3D.new()
	node.name = "Smoke"
	node.amount = SMOKE_AMOUNT
	node.lifetime = SMOKE_LIFETIME
	node.preprocess = 0.0
	node.emitting = false
	# En el marco de la casa: el origen flotante mueve el planeta, y con él el humo ya echado.
	node.local_coords = true
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_aabb = AABB(Vector3(-8, -1, -8), Vector3(16, 14, 16))
	var mat := ParticleProcessMaterial.new()
	mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	mat.emission_sphere_radius = 0.2
	mat.direction = Vector3.UP
	mat.spread = 10.0
	mat.initial_velocity_min = SMOKE_RISE.x
	mat.initial_velocity_max = SMOKE_RISE.y
	mat.damping_min = 0.05
	mat.damping_max = 0.15
	mat.angle_min = -180.0
	mat.angle_max = 180.0
	mat.angular_velocity_min = -12.0
	mat.angular_velocity_max = 12.0
	mat.scale_min = 0.7
	mat.scale_max = 1.2
	mat.scale_curve = BurstParticles.curve([Vector2(0.0, 0.35), Vector2(1.0, 2.6)])
	mat.color = SMOKE_COLOR
	mat.color_ramp = BurstParticles.ramp([0.0, 0.12, 0.6, 1.0],
		[Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.42), Color(1, 1, 1, 0.22), Color(1, 1, 1, 0.0)])
	node.process_material = mat
	node.draw_pass_1 = _puff()
	return node


static func _puff() -> QuadMesh:
	if _smoke_mesh == null:
		_smoke_mesh = QuadMesh.new()
		_smoke_mesh.size = Vector2(1.0, 1.0)
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
		gradient.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)])
		var disc := GradientTexture2D.new()
		disc.gradient = gradient
		disc.fill = GradientTexture2D.FILL_RADIAL
		disc.fill_from = Vector2(0.5, 0.5)
		disc.fill_to = Vector2(1.0, 0.5)
		disc.width = 64
		disc.height = 64
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.albedo_texture = disc
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mat.roughness = 1.0
		_smoke_mesh.material = mat
	return _smoke_mesh


# --- Remates ---------------------------------------------------------------------------------------

## Los remates, de lo que sigue en pie de [grid]: el tronco de la cumbrera, las lajas de las limatesas,
## las coronas de las chimeneas, los flecos del alero y los marcos de la puerta y las ventanas.
func _rebuild_decor(grid: GridBase) -> void:
	_filled.clear()
	var wood := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stone := SurfaceTool.new()
	stone.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fringe := SurfaceTool.new()
	fringe.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(entity_id)
	for roof: Dictionary in HouseDesign.roofs(design):
		if roof.crest:
			_ridge_log(wood, grid, roof)
		if (roof.rect as Rect2i).has_area():
			_hip_slabs(stone, grid, rng, roof)
		_finial(wood, grid, roof)
		_eave_fringe(fringe, grid, roof)
	_crowns(stone, grid, rng)
	_pew_meshes(wood, grid)
	_window_frames(wood, grid)
	_door_frame(wood, grid)
	_bell_beam(wood, grid)
	var mesh := ArrayMesh.new()
	_commit(wood, mesh, BlockDatabase.get_material_by_id(HouseDesign.TIMBER))
	_commit(stone, mesh, BlockDatabase.get_material_by_id(HouseDesign.WALL))
	_commit(fringe, mesh, null, _fringe())
	_decor.mesh = mesh if mesh.get_surface_count() > 0 else null


## El tronco de las cumbreras del tejado [roof] (casas larga y en L, nave de la iglesia), por tramos: en
## cada pieza de cresta que queda (la cumbrera, su remate y el cruce de las dos cumbreras de la L), del
## centro hacia cada vecina de su mismo anillo; en el remate asoma un poco hacia la punta.
func _ridge_log(st: SurfaceTool, grid: GridBase, roof: Dictionary) -> void:
	var cell := HouseDesign.CELL
	var levels: Dictionary = roof.levels
	var top: int = roof.top
	var crest := [BlockDatabase.BLOCK_THATCH_RIDGE_ID, BlockDatabase.BLOCK_THATCH_RIDGE_END_ID,
		BlockDatabase.BLOCK_THATCH_HIP_VALLEY_ID]
	for c: Vector2i in roof.cells:
		var k: int = levels[c]
		if int(HouseDesign.roof_piece(levels, c)[0]) not in crest or not grid.has_block(Vector3i(c.x, top + k, c.y)):
			continue
		var center := Vector3(c.x + 0.5, top + k + 0.5 + ThatchRoofMesh.THICKNESS + LOG_RADIUS * 0.55 + LOG_LIFT,
			c.y + 0.5) * cell
		var ends: Array[Vector3] = []
		for n: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
			if int(levels.get(c + n, -1)) >= k:
				ends.append(Vector3(n.x, 0, n.y))
		if ends.size() == 2 and ends[0] == -ends[1]:
			_log(st, center - ends[0] * 0.5 * cell, center + ends[0] * 0.5 * cell)
		else:
			for e in ends:
				_log(st, center - e * 0.15 * cell, center + e * 0.5 * cell)


## El pináculo: un palo curtido con su remate en la punta de los tejados que acaban en una sola celda
## (torres, casa redonda y la casa larga cuadrada); en la torre de la iglesia, una cruz de madera, más
## alta, con el travesaño de frente a la puerta.
func _finial(st: SurfaceTool, grid: GridBase, roof: Dictionary) -> void:
	var levels: Dictionary = roof.levels
	var r := 0
	for k: int in levels.values():
		r = maxi(r, k)
	var tops: Array[Vector2i] = []
	for c: Vector2i in roof.cells:
		if int(levels[c]) == r:
			tops.append(c)
	var top := int(roof.top) + r
	if tops.size() != 1 or not grid.has_block(Vector3i(tops[0].x, top, tops[0].y)):
		return
	var cell := HouseDesign.CELL
	var base := Vector3(tops[0].x + 0.5, top + 0.5 + ThatchRoofMesh.THICKNESS - 0.15, tops[0].y + 0.5) * cell
	if str(design.get("shape", "")) == "bell":
		var tall := CROSS_SIZE.x * cell
		_log(st, base, base + Vector3.UP * tall, CROSS_SIZE.z)
		var arm := base + Vector3.UP * tall * 0.68
		_log(st, arm + Vector3.LEFT * CROSS_SIZE.y * 0.5 * cell, arm + Vector3.RIGHT * CROSS_SIZE.y * 0.5 * cell,
			CROSS_SIZE.z * 0.85)
		return
	_log(st, base, base + Vector3.UP * FINIAL_HEIGHT * cell, 0.07)
	_box(st, Transform3D(Basis(Vector3.UP, PI * 0.25), base + Vector3.UP * (FINIAL_HEIGHT + 0.06) * cell),
		Vector3(0.2, 0.16, 0.2) * cell)


## La viga de la campana, de muro a muro de la sala por el centro de la torre, metida en los dos.
func _bell_beam(st: SurfaceTool, grid: GridBase) -> void:
	if str(design.get("shape", "")) != "bell":
		return
	var cell := HouseDesign.CELL
	var tower := HouseDesign.tower_rect(design)
	var w := tower.size.x
	var c := HouseDesign.tower_center(design).y
	var row := HouseDesign.height(design)
	var x0 := tower.position.x
	if not grid.has_block(Vector3i(x0, row, c)) or not grid.has_block(Vector3i(x0 + w - 1, row, c)):
		return
	var pivot := HouseDesign.bell_pivot(design)
	_box(st, Transform3D(Basis.IDENTITY, Vector3((x0 + w * 0.5) * cell, HouseDesign.beam_height(design), pivot.z)),
		Vector3((w - 0.6) * cell, BEAM_SIZE.x, BEAM_SIZE.y))


## Los bancos de la nave de la iglesia, de madera curtida, donde sigue el suelo: el asiento, el respaldo
## algo echado atrás, una tabla de canto en cada punta y otra debajo en cada junta de celdas.
func _pew_meshes(st: SurfaceTool, grid: GridBase) -> void:
	var cell := HouseDesign.CELL
	var board := HouseDesign.PEW_BOARD
	var seat_y := 1.0 + HouseDesign.PEW_SEAT
	var depth := HouseDesign.PEW_DEPTH
	for row in HouseDesign.pew_rows(design):
		var z := int(row.z) + HouseDesign.PEW_Z
		var xa := int(row.x0) + board
		var xb := int(row.x1) + 1 - board
		if not grid.has_block(Vector3i(int(row.x0), 0, int(row.z))):
			continue
		var mid := (xa + xb) * 0.5
		var length := xb - xa
		_box(st, Transform3D(Basis.IDENTITY, Vector3(mid, seat_y - board * 0.5, z) * cell),
			Vector3(length, board, depth) * cell)
		# El respaldo, detrás (+Z: quien se sienta mira a -Z), echado atrás.
		var low := seat_y + 0.1
		var high := 1.0 + HouseDesign.PEW_BACK
		_box(st, Transform3D(Basis(Vector3.RIGHT, 0.12), Vector3(mid, (low + high) * 0.5, z + depth * 0.5 + 0.01) * cell),
			Vector3(length, high - low, 0.04) * cell)
		_box(st, Transform3D(Basis.IDENTITY, Vector3(mid, seat_y - 0.12, z + depth * 0.5 - 0.02) * cell),
			Vector3(length, 0.07, 0.04) * cell)
		for x: float in [xa + board * 0.5, xb - board * 0.5]:
			_box(st, Transform3D(Basis.IDENTITY, Vector3(x, 1.0 + HouseDesign.PEW_BACK * 0.5, z + 0.03) * cell),
				Vector3(board, HouseDesign.PEW_BACK, depth + 0.1) * cell)
		for x in range(int(row.x0) + 1, int(row.x1) + 1):
			_box(st, Transform3D(Basis.IDENTITY, Vector3(x, 1.0 + (HouseDesign.PEW_SEAT - board) * 0.5, z) * cell),
				Vector3(0.04, HouseDesign.PEW_SEAT - board, depth - 0.08) * cell)


## Las lajas por las limatesas del tejado [roof], a trechos desiguales, donde sigue su pieza (la de la
## esquina del anillo o el remate).
func _hip_slabs(st: SurfaceTool, grid: GridBase, rng: RandomNumberGenerator, roof: Dictionary) -> void:
	var cell := HouseDesign.CELL
	var rect: Rect2i = roof.rect
	var levels: Dictionary = roof.levels
	var top: int = roof.top
	for hip: Array in HouseDesign.hip_lines(rect, top):
		var from: Vector3 = hip[0]
		var to: Vector3 = hip[1]
		var along := (to - from).normalized()
		var length := from.distance_to(to)
		var t := rng.randf_range(0.25, 0.5)
		while t < length - 0.2:
			var at := from + along * t
			t += rng.randf_range(SLAB_STEP.x, SLAB_STEP.y)
			var c := at / cell
			var key := Vector2i(floori(c.x), floori(c.z))
			# Las que caen dentro de la torre (la nave de la iglesia), no.
			if not roof.cells.has(key):
				continue
			var under := Vector3i(key.x, top + int(levels[key]), key.y)
			if not grid.has_block(under):
				continue
			_slab(st, at, along, rng)


## Las coronas de las chimeneas: un anillo de piedras gordas alrededor de la boca.
func _crowns(st: SurfaceTool, grid: GridBase, rng: RandomNumberGenerator) -> void:
	var cell := HouseDesign.CELL
	for i in HouseDesign.chimney_columns(design).size():
		var mouth := HouseDesign.chimney_mouth(design, i)
		if not grid.has_block(Vector3i((mouth / cell).floor()) + Vector3i.DOWN):
			continue
		var side := CROWN_SIZE.x
		var h := CROWN_SIZE.y
		for k in 4:
			var rot := Basis(Vector3.UP, PI * 0.5 * k)
			var length := side * rng.randf_range(0.72, 0.95)
			var size := Vector3(length, h * rng.randf_range(0.8, 1.15), side * rng.randf_range(0.26, 0.34))
			var center := mouth + rot * Vector3(rng.randf_range(-0.12, 0.12), size.y * 0.5 - 0.05,
				(side - size.z) * 0.5 * -1.0)
			_box(st, Transform3D(rot * Basis(Vector3.UP, rng.randf_range(-0.06, 0.06)), center), size)


## Los flecos del alero del tejado [roof]: una tira de puntas de paja colgando del canto de cada pieza del
## anillo de abajo que sigue en pie, por cada lado que da afuera (en lo redondo, siguiendo los escalones).
func _eave_fringe(st: SurfaceTool, grid: GridBase, roof: Dictionary) -> void:
	var cell := HouseDesign.CELL
	var top: int = roof.top
	var levels: Dictionary = roof.levels
	var y0 := top * cell - FRINGE_DROP
	var y1 := top * cell + FRINGE_RISE
	for c: Vector2i in roof.cells:
		if int(levels[c]) != 0 or not grid.has_block(Vector3i(c.x, top, c.y)):
			continue
		for n: Vector2i in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
			if levels.has(c + n):
				continue
			var out := Vector3(n.x, 0, n.y)
			# A lo largo del canto, con lo de fuera a la izquierda (como el frente horario de Godot).
			var dir := Vector3(-out.z, 0, out.x)
			var a := (Vector3(c.x + 0.5, 0, c.y + 0.5) + out * 0.5 - dir * 0.5) * cell + out * 0.03
			var b := a + dir * cell
			# Por arriba, contra el canto de la paja; por abajo, algo hacia fuera.
			var a_low := a + out * 0.06
			var b_low := b + out * 0.06
			var u := a.dot(dir)
			var quad := [
				[Vector3(a.x, y1, a.z), Vector2(u, 0.0)], [Vector3(b.x, y1, b.z), Vector2(u + cell, 0.0)],
				[Vector3(b_low.x, y0, b_low.z), Vector2(u + cell, 1.0)], [Vector3(a_low.x, y0, a_low.z), Vector2(u, 1.0)],
			]
			for idx: int in [0, 1, 2, 0, 2, 3]:
				_vertex(st, quad[idx][0], out, quad[idx][1])


## El marco hondo de cada ventana que sigue abierta: dos jambas, el dintel y la peana de madera, metidos
## en el hueco cerca de la cara de fuera; dejan un ventanuco de poco más de medio metro.
func _window_frames(st: SurfaceTool, grid: GridBase) -> void:
	var cell := HouseDesign.CELL
	for window: Dictionary in HouseDesign.windows(design):
		var c: Vector3i = window.cell
		if grid.has_block(c) or not grid.has_block(c + Vector3i.UP) and not grid.has_block(c + Vector3i.DOWN):
			continue
		var n := Vector3(window.n)
		var a := Vector3.UP.cross(n).normalized()
		var basis := Basis(a, Vector3.UP, n)
		var center := (Vector3(c) + Vector3.ONE * 0.5 + n * (0.5 - WINDOW_INSET - WINDOW_DEPTH * 0.5)) * cell
		var side := WINDOW_FRAME.x
		var lintel := WINDOW_FRAME.y
		var sill := WINDOW_FRAME.z
		for s: float in [-1.0, 1.0]:
			_box(st, Transform3D(basis, center + basis * Vector3(s * (0.5 - side * 0.5), 0.0, 0.0) * cell),
				Vector3(side, 1.0, WINDOW_DEPTH) * cell)
		_box(st, Transform3D(basis, center + basis * Vector3(0.0, 0.5 - lintel * 0.5, 0.0) * cell),
			Vector3(1.0 - side * 2.0, lintel, WINDOW_DEPTH) * cell)
		# La peana sale algo por fuera del muro.
		_box(st, Transform3D(basis, center + basis * Vector3(0.0, -0.5 + sill * 0.5, WINDOW_INSET * 0.5 + 0.03) * cell),
			Vector3(1.0 - side * 2.0 + 0.08, sill, WINDOW_DEPTH + WINDOW_INSET + 0.06) * cell)


## El marco de la puerta, por fuera del muro (jambas y dintel de madera curtida, que dejan la hoja
## metida), y el escalón de tablas delante, sobre el suelo allanado.
func _door_frame(st: SurfaceTool, grid: GridBase) -> void:
	var cell := HouseDesign.CELL
	var info := HouseDesign.door(design)
	var dx: int = info.x
	var dw: int = info.width
	var wall: int = info.z
	var z := float(wall + 1)
	var open := not grid.has_block(Vector3i(dx, 1, wall))
	if not open or not grid.has_block(Vector3i(dx, 1 + HouseDesign.DOOR_HEIGHT, wall)):
		return
	var w := DOOR_FRAME.x
	var depth := DOOR_FRAME.y
	var bottom := 1.0
	var top := 1.0 + HouseDesign.DOOR_HEIGHT
	for x: float in [dx - w * 0.5, dx + dw + w * 0.5]:
		_box(st, Transform3D(Basis.IDENTITY, Vector3(x, (bottom + top + w) * 0.5, z + depth * 0.5) * cell),
			Vector3(w, top - bottom + w, depth) * cell)
	_box(st, Transform3D(Basis.IDENTITY, Vector3(dx + dw * 0.5, top + w * 0.5, z + depth * 0.5 + 0.01) * cell),
		Vector3(dw + w * 2.0 + 0.16, w, depth + 0.02) * cell)
	# El escalón: su cara de arriba, a ras del suelo de dentro.
	_box(st, Transform3D(Basis.IDENTITY, Vector3(dx + dw * 0.5, bottom - 0.01 - STEP_SIZE.y * 0.5, z + STEP_SIZE.x * 0.5) * cell),
		Vector3(dw + STEP_SPARE * 2.0, STEP_SIZE.y, STEP_SIZE.x) * cell)


## Pega a [mesh] lo que haya recibido [st], con el material de [material] (o [override]).
func _commit(st: SurfaceTool, mesh: ArrayMesh, material: BuildMaterial, override: Material = null) -> void:
	if not _filled.has(st):
		return
	st.generate_tangents()
	st.commit(mesh)
	var surface := override if override != null else (material.surface_material if material != null else null)
	if surface != null:
		mesh.surface_set_material(mesh.get_surface_count() - 1, surface)


static func _fringe() -> ShaderMaterial:
	if _fringe_material == null:
		_fringe_material = ShaderMaterial.new()
		_fringe_material.shader = FRINGE_SHADER
		_fringe_material.set_shader_parameter("albedo_tex", STRAW_ALBEDO)
	return _fringe_material


## Un tronco de [a] a [b] (marco de la casa) de [radius] m: un prisma de ocho caras con las puntas tapadas.
func _log(st: SurfaceTool, a: Vector3, b: Vector3, radius := LOG_RADIUS) -> void:
	var axis := (b - a).normalized()
	var side := axis.cross(Vector3.UP)
	if side.length_squared() < 1e-6:
		side = axis.cross(Vector3.RIGHT)
	side = side.normalized()
	var up := side.cross(axis).normalized()
	var sides := 8
	var ring: Array[Vector3] = []
	for i in sides:
		var angle := TAU * i / sides
		ring.append((side * cos(angle) + up * sin(angle)) * radius)
	var length := a.distance_to(b)
	for i in sides:
		var n0 := ring[i].normalized()
		var n1 := ring[(i + 1) % sides].normalized()
		var p0 := a + ring[i]
		var p1 := a + ring[(i + 1) % sides]
		var u0 := float(i) / sides * TAU * radius
		var u1 := float(i + 1) / sides * TAU * radius
		_vertex(st, p0, n0, Vector2(u0, 0.0))
		_vertex(st, p1 + axis * length, n1, Vector2(u1, length))
		_vertex(st, p0 + axis * length, n0, Vector2(u0, length))
		_vertex(st, p0, n0, Vector2(u0, 0.0))
		_vertex(st, p1, n1, Vector2(u1, 0.0))
		_vertex(st, p1 + axis * length, n1, Vector2(u1, length))
	for end: Array in [[a, -axis], [b, axis]]:
		var center: Vector3 = end[0]
		var normal: Vector3 = end[1]
		for i in sides:
			var p0: Vector3 = center + ring[i]
			var p1: Vector3 = center + ring[(i + 1) % sides]
			var tri := [center, p1, p0] if normal == -axis else [center, p0, p1]
			# El frente de Godot es horario visto desde fuera.
			if ((tri[1] - tri[0]) as Vector3).cross(tri[2] - tri[0]).dot(normal) > 0.0:
				tri = [tri[0], tri[2], tri[1]]
			for p: Vector3 in tri:
				_vertex(st, p, normal, Vector2((p - center).dot(side), (p - center).dot(up)))


## Una laja de piedra en [at] a lo largo de [along], con su tamaño y su giro un poco al azar.
func _slab(st: SurfaceTool, at: Vector3, along: Vector3, rng: RandomNumberGenerator) -> void:
	var flat := Vector3(along.x, 0.0, along.z).normalized()
	var across := flat.cross(Vector3.UP).normalized()
	var normal := across.cross(along).normalized()
	if normal.y < 0.0:
		normal = -normal
	var basis := Basis(along, normal, along.cross(normal).normalized())
	basis = basis * Basis(Vector3.UP, rng.randf_range(-0.35, 0.35)) * Basis(Vector3.RIGHT, rng.randf_range(-0.12, 0.12))
	var size := SLAB_SIZE * Vector3(rng.randf_range(0.7, 1.25), rng.randf_range(0.7, 1.3), rng.randf_range(0.7, 1.2))
	_box(st, Transform3D(basis, at + normal * (size.y * 0.3 + SLAB_LIFT)), size)


## Una caja de [size] con el centro y el giro de [xform] (marco de la casa).
func _box(st: SurfaceTool, xform: Transform3D, size: Vector3) -> void:
	var h := size * 0.5
	for axis in 3:
		for sign: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = sign
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			var v := n.cross(u)
			var c := n * h
			var corners: Array[Vector3] = []
			for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				corners.append(c + u * h * q.x + v * h * q.y)
			var world_n := (xform.basis * n).normalized()
			# El frente de Godot es horario visto desde fuera: 0, 2, 1 y 0, 3, 2.
			for idx: int in [0, 2, 1, 0, 3, 2]:
				var p := xform * corners[idx]
				_vertex(st, p, world_n, Vector2(p.dot(xform.basis * u), p.dot(xform.basis * v)))


func _vertex(st: SurfaceTool, p: Vector3, n: Vector3, uv: Vector2) -> void:
	_filled[st] = true
	st.set_normal(n)
	st.set_uv(uv)
	st.add_vertex(p)


# --- Guardado --------------------------------------------------------------------------------------

func get_save_data() -> Dictionary:
	var data := SavedTransform.of(self)
	data.merge({"design": design, "grid": grid_id})
	return data


func restore_save_data(data: Dictionary) -> void:
	SavedTransform.restore(self, data)
	design = HouseDesign.normalize(data.get("design", {}))
	grid_id = str(data.get("grid", ""))
	_fires.clear()
	_decor_version = -1
	_orphan_left = ORPHAN_GRACE
	_check_left = 0.0
