class_name DynamicGridBody
extends RigidBody3D

## RigidBody3D de una grid dinámica: gravedad planetaria + flotación de Arquímedes (empuje
## por volumen sumergido de las cajas de colisión fusionadas; masa de construcción por material),
## inundación por compartimentos interiores (analizados en worker thread) y movimiento
## según movement_type (barco; vehículo y nave pendientes).

enum MovementType { BOAT, LAND_VEHICLE, SPACESHIP }

## Grupo de todos los cuerpos dinámicos en juego.
const GROUP := &"dynamic_grid_body"

## Cuerpos en juego, resueltos una vez por frame de física. Lo comparten los chequeos de spawn
## de la fauna y los barridos de impacto de cada criatura, que si no harían una búsqueda cada uno.
static var _in_play_frame: int = -1
static var _in_play: Array[Node] = []


static func bodies_in_play(tree: SceneTree) -> Array[Node]:
	if tree == null:
		return []
	var frame := Engine.get_physics_frames()
	if frame != _in_play_frame:
		_in_play_frame = frame
		_in_play = tree.get_nodes_in_group(GROUP)
	return _in_play


## El cuerpo del que cuelga [node] (él mismo, o lo plantado en cubierta: una cama, un banco), o null.
static func holding(node: Node) -> DynamicGridBody:
	while node != null:
		if node is DynamicGridBody:
			return node
		node = node.get_parent()
	return null


## Celdas (m) de bodies_near y alcance máximo que cubren sus listas.
const NEAR_CELL := 64.0
const NEAR_MAX_REACH := 96.0
static var _near_frame: int = -1
static var _near_cells: Dictionary = {}
static var _near_bodies: Array[Node] = []
static var _near_centers := PackedVector3Array()
static var _near_radii := PackedFloat32Array()
## Un cuerpo y su posición al calcular las esferas. Dentro de un frame de física solo la mueve un
## rebase del origen flotante (corre con prioridad 100, a mitad de la fauna): si cambia, se recalcula.
static var _near_anchor: Node3D
static var _near_anchor_position := Vector3.ZERO


## Cuerpos en juego que pueden cumplir contains_point(point, reach) en este frame de física. Es un
## superconjunto y quien llama sigue con la prueba exacta, pero deja fuera los restos a kilómetros:
## cada pez comprobaba todos los cascos del mundo dos veces por tick. Las criaturas de una misma
## celda comparten la lista.
static func bodies_near(tree: SceneTree, point: Vector3, reach: float) -> Array[Node]:
	# contains_point suma el margen por eje: la esquina de la caja ampliada queda a reach·√3.
	if tree == null or reach * sqrt(3.0) > NEAR_MAX_REACH:
		return bodies_in_play(tree)
	var frame := Engine.get_physics_frames()
	if frame != _near_frame or (is_instance_valid(_near_anchor)
			and _near_anchor.global_position != _near_anchor_position):
		_rebuild_near(tree, frame)
	var cell := Vector3i((point / NEAR_CELL).floor())
	var cached: Variant = _near_cells.get(cell)
	if cached != null:
		return cached
	var center := (Vector3(cell) + Vector3.ONE * 0.5) * NEAR_CELL
	var limit := NEAR_CELL * sqrt(3.0) * 0.5 + NEAR_MAX_REACH
	var near: Array[Node] = []
	for i in _near_bodies.size():
		if center.distance_to(_near_centers[i]) - _near_radii[i] <= limit:
			near.append(_near_bodies[i])
	_near_cells[cell] = near
	return near


static func _rebuild_near(tree: SceneTree, frame: int) -> void:
	_near_frame = frame
	_near_cells.clear()
	_near_bodies.clear()
	_near_centers.clear()
	_near_radii.clear()
	_near_anchor = null
	for node in bodies_in_play(tree):
		if not is_instance_valid(node) or not node is DynamicGridBody:
			continue
		var body := node as DynamicGridBody
		var sphere := body._hull_sphere()
		if sphere.w < 0.0:
			continue # Sin casco: contains_point nunca da true.
		if _near_anchor == null:
			_near_anchor = body
			_near_anchor_position = body.global_position
		_near_bodies.append(body)
		_near_centers.append(Vector3(sphere.x, sphere.y, sphere.z))
		_near_radii.append(sphere.w)


@export var movement_type: MovementType = MovementType.BOAT
@export var damage_enabled: bool = true
@export var turn_speed: float = 2.0
@export_range(0.0, 90.0, 1.0) var boat_turn_rate_degrees := 25.0
@export var buoyancy_lod_distance: float = 150.0
@export var linear_drag: float = 0.3
## El casco corta el agua de proa y resiste la deriva de costado. También actúa sin velas.
@export_range(0.01, 1.0, 0.01) var boat_forward_drag: float = 0.08
@export var heave_drag: float = 1.0
@export var angular_drag: float = 0.15
## Tasa (1/s) a la que se frena el balance y el cabeceo en el agua. Ver _apply_tilt_drag.
@export var tilt_drag: float = 1.5
## Olas más cortas que esta fracción de la eslora no mueven el casco. Ver _wave_filter_length.
@export var wave_filter: float = 1.0
@export var flood_capacity_factor: float = 0.9

const WATER_DENSITY := 1000.0
const MIN_MASS := 10.0
## Sondas de ola, una por cuadrante del casco: el mínimo para ajustar el plano de la superficie bajo él.
const WAVE_PROBES := 4
## Un eje de caja que sube menos que esta fracción de la altura de la caja se trata como paralelo a la
## superficie en _clip_box. Por encima, el error de redondeo del reparto es despreciable en doble
## precisión; por debajo, lo que se ignora es menos de un milímetro de inclinación.
const CLIP_EPS := 0.001
## Celdas en que se agrega el casco para la flotación lejana: franjas de manga × franjas de eslora ×
## capas de LOD_LAYER metros (como mucho LOD_MAX_LAYERS). Ver _build_lod_boxes.
const LOD_BEAM_BINS := 4
const LOD_LENGTH_BINS := 2
const LOD_LAYER := 1.0
const LOD_MAX_LAYERS := 16

const WAKE_SPACING := 3.0
const WAKE_LIFETIME := 12.0
const WAKE_MAX_POINTS := 64
# Velocidad mínima RESPECTO AL AGUA para abrir estela. Con corriente, la velocidad sobre el fondo y
# la que corta el agua difieren mucho, y un umbral alto enciende y apaga la estela según el rumbo.
const WAKE_MIN_SPEED := 1.0

# Segundos sin ediciones antes de relanzar el análisis de interiores (coalesce de ráfagas).
const INTERIOR_DEBOUNCE := 0.3

# Frames de física entre reevaluaciones del estado de inundación, y desplazamiento radial
# (m) que fuerza una reevaluación antes de tiempo (caídas o hundimientos rápidos).
const FLOOD_RECALC_FRAMES := 4
const FLOOD_RECALC_HEAVE := 0.25

## Velocidad de cierre (m/s) por debajo de la cual un contacto no hace daño. El umbral va sobre la
## velocidad, no sobre el impulso: un casco posado en tierra genera contactos permanentes cuyo
## impulso es el peso del barco entero, y con ese criterio se autodestruiría al varar.
const IMPACT_MIN_SPEED := 6.0
## Fracción de la energía cinética del cierre que se convierte en destrucción.
const IMPACT_ENERGY_FACTOR := 0.35
## Masa (kg) máxima que cuenta como concentrada en el punto de impacto. Con la masa entera, el daño
## escala con el tamaño del casco y un carguero que roza el suelo se abre en canal: lo que rompe es
## la parte que choca, no el barco completo.
const IMPACT_MAX_EFFECTIVE_MASS := 20000.0
## Frames de física de espera tras un impacto, para que un rebote no siga triturando el casco.
const IMPACT_COOLDOWN_FRAMES := 8
## Parte de la energía que se lleva la estructura estática golpeada. No conserva energía: es un
## mando independiente para decidir cuánto aguanta un muelle frente a un barco.
const IMPACT_VICTIM_SHARE := 0.6

const MAX_CONTACTS_REPORTED := 8

## Lo más deprisa (m/s) que el cuerpo sube hacia arriba (lejos del centro del planeta). Ni las olas, ni
## el oleaje del monstruo, ni embestir una orilla lo suben así: más es un cuerpo que sale despedido de un
## solape (algo metido en el casco: un CharacterBody, que no cede, o el terreno al ganar detalle su
## colisión). Se recorta y se avisa en consola con lo que tocaba, para dar con la causa.
const MAX_RISE_SPEED := 15.0
var _rise_clamped := false

## Ancla: solo se echa con el barco casi parado respecto al agua (m/s, la velocidad del indicador).
## Sujeta el centro del casco con un muelle de amortiguación crítica (pulsación en rad/s) sobre el
## plano horizontal y frena la guiñada (1/s); el oleaje lo sigue levantando y escorando. A más de
## ANCHOR_DRAG metros del punto el ancla garrea: se arrastra por el fondo detrás del casco.
const ANCHOR_MAX_SPEED := 1.2
const ANCHOR_STIFFNESS := 0.8
const ANCHOR_YAW_DRAG := 2.0
const ANCHOR_DRAG := 15.0

## Segundos sin ediciones antes de comprobar si el casco se ha partido. Solo quitar bloques puede
## desconectar algo, así que el análisis se marca desde on_block_removed y no desde mark_points_dirty.
const SPLIT_DEBOUNCE := 0.35
## Piezas con menos bloques que esto no merecen un cuerpo propio: se disuelven en cascotes. Un
## RigidBody3D por cada cubo suelto de un naufragio sale carísimo y no aporta nada.
const SPLIT_MIN_BLOCKS := 4

## Retirada de restos. can_sleep está desactivado a propósito (dormido no recibiría las fuerzas
## custom), así que cada pieza desprendida se integra para siempre: una batalla dejaba cascos a la
## deriva que nunca se iban. Solo se retiran piezas nacidas de una rotura, nunca lo que construyó
## el jugador, y solo si son pequeñas, están quietas y lejos.
const DERELICT_MAX_BLOCKS := 12
const DERELICT_DISTANCE := 300.0
const DERELICT_SPEED := 1.0
const DERELICT_SETTLE_TIME := 25.0
## Lo que tarda en desvanecerse un pedazo. Los trozos de hasta DERELICT_MAX_BLOCKS que salen de
## una rotura o de un derrumbe ya no se quedan esperando la retirada: se van en el momento.
const DEBRIS_FADE_TIME := 1.2
var _fading := false
var _fade_meshes: Array = []

var planet_node: Node3D = null

## Corriente que vio el casco en el último paso de física y masa de agua desplazada. Solo diagnóstico:
## los lee el comando 'drift' para comparar la velocidad del agua con la del barco.
var last_water_flow: Vector3 = Vector3.ZERO
var last_displaced_mass: float = 0.0
## Muestras de ola independientes usadas en el último paso: con una sola, el casco flota sobre un
## plano y no cabecea. Solo diagnóstico.
var last_wave_samples: int = 0

var _water_sampler: WaterHeightSampler = null
var _wake_points: Array = []
## Popa en coordenadas locales del casco, para recalcular la cabeza de la estela en cada frame
## renderizado. Ver get_wake_head_offset.
var _wake_stern_local: Vector3 = Vector3.ZERO
var _wake_active: bool = false

var _grids: Array = []
var _box_pos := PackedVector3Array()
var _box_half := PackedVector3Array()
var _box_vol := PackedFloat32Array()
var _box_buoyant := PackedByteArray()
var _agg_pos := PackedVector3Array()
var _agg_half := PackedVector3Array()
var _agg_vol := PackedFloat32Array()
var _agg_buoyant := PackedByteArray()
var _aggregate_box: Dictionary = {}
## Muchos animales consultan el mismo casco en un paso; sólo invertir al cambiar su pose.
var _hull_query_transform := Transform3D.IDENTITY
var _hull_query_inverse := Transform3D.IDENTITY
var _drag_length_sq: float = 1.0
## Longitud de onda (m) por debajo de la cual el oleaje no cuenta para la flotación. Un casco real
## integra la presión en toda su eslora y la mar más corta que él se le anula a lo largo; las cuatro
## sondas puntuales a ±¼ de eslora la dejaban pasar entera. En un casco de 24 m el picado de 7–9 m
## caía justo en su periodo de cabeceo (~2 s) y lo tenía meciéndose sin parar. El rampeo
## smoothstep(L/2, 3L/2) del espectro reproduce bien el par de cabeceo de la eslora integrada.
var _wave_filter_length: float = 0.0
var _recalc_boxes: bool = true
## Sube cada vez que se rehacen las cajas del casco: los remos recolocan sus bancadas.
var _hull_version := 0
var _is_being_controlled: bool = false

var _flood_volume: float = 0.0
var _flood_capacity: float = 0.0
var _flood_local_centroid: Vector3 = Vector3.ZERO
var _flood_recalc_countdown: int = 0
var _flood_last_radius: float = 0.0
var _flood_dirty: bool = true
var _dry_boxes_cache: Array = []
var _dry_boxes_dirty: bool = true
var _compartments: Array = []
var _breached_comps: Array = []
var _interior_cell_size: float = 0.0
var _interior_dirty: bool = false
var _interior_debounce: float = 0.0
var _analysis_running: bool = false
var _analysis_task_id: int = -1
## Ocupación de las celdas navales entre análisis (ShipInteriorAnalyzer.analyze): editar un barco
## grande solo recalcula las celdas nuevas. Solo la toca el worker, de uno en uno.
var _shape_cache: Dictionary = {}

var sailing := BoatSailing.new()
var _sails_dirty := true
## Los pone PlayerSailing y los borra al dejar el barco o abrir una interfaz.
var steering_input := 0.0
var _oars: BoatOars
## Ancla echada y su punto en el fondo, en espacio local del planeta (inmune al rebase del origen
## flotante). Se guarda con la partida; se queda echada aunque el jugador baje a tierra.
var anchored := false
var _anchor_local := Vector3.ZERO
var _anchor: BoatAnchor

## Velocidad del paso de física anterior, para medir la aproximación de un contacto antes de que
## el solver la absorba. Ver _detect_impact.
var _prev_lin_vel: Vector3 = Vector3.ZERO
var _prev_ang_vel: Vector3 = Vector3.ZERO
var _impact_cooldown: int = 0

var _split_dirty: bool = false
var _split_debounce: float = 0.0
var _split_running: bool = false
var _split_task_id: int = -1
## Grids tal y como estaban al lanzar el análisis. El reparto viene indexado por posición, y si
## _grids cambia mientras el worker trabaja los índices apuntarían a otra grid.
var _split_grids: Array = []
## edit_version de cada una en ese momento, para detectar en O(grids) que el reparto es viejo.
var _split_versions := PackedInt32Array()

## True solo en los cuerpos nacidos de una rotura. Lo que colocó el jugador nunca se autorretira,
## por pequeño que quede: borrar propiedad del jugador sin avisar es peor que acumular cuerpos.
## OJO: no se serializa, así que tras cargar una partida los restos vuelven como si los hubiera
## construido el jugador y ya no se retiran nunca. Es deliberado —cargar no debe borrar nada—,
## pero significa que la limpieza solo actúa dentro de la sesión en la que se rompió el casco.
var spawned_from_split: bool = false
## Lejos de todos los jugadores (más de FAR_FREEZE_DISTANCE) el cuerpo se congela: estático en Jolt y
## sin tick, quieto donde estaba, sin que el terreno de baja resolución de lejos lo zarandee. Vuelve a
## menos de FAR_WAKE_DISTANCE con la velocidad que tenía. Lo decide GridManager (set_far_frozen):
## congelado no tiene tick propio. Uno pilotado no se congela nunca.
const FAR_FREEZE_DISTANCE := 550.0
const FAR_WAKE_DISTANCE := 450.0
## Un barco anclado o varado (quieto y apoyado) no necesita simularse tan lejos: se congela a
## partir de aquí. Deja de mecerse, que a esa distancia solo se nota con mala mar.
const IDLE_FREEZE_DISTANCE := 150.0
const IDLE_WAKE_DISTANCE := 120.0
const IDLE_SPEED := 0.1


## True si el cuerpo puede congelarse a IDLE_FREEZE_DISTANCE: nadie al mando y anclado o varado.
func is_idle_for_freeze() -> bool:
	if _is_being_controlled:
		return false
	if anchored:
		return true
	return _contacts > 0 and linear_velocity.length_squared() < IDLE_SPEED * IDLE_SPEED \
		and angular_velocity.length_squared() < IDLE_SPEED * IDLE_SPEED
var far_frozen: bool = false
var _frozen_linear := Vector3.ZERO
var _frozen_angular := Vector3.ZERO
## Lo que cuesta el cuerpo (µs) desde la última lectura del visor de grids (take_cost_sample): su
## tick de física (suma, máximo y cuántos), su _integrate_forces y los contactos del último paso.
## Con profile_sections, además, el reparto del tick por partes (_section).
static var profile_sections := false
var _cost_sum: int = 0
var _cost_max: int = 0
var _cost_ticks: int = 0
var _forces_sum: int = 0
var _contacts: int = 0
var _sections: Dictionary = {}
var _section_at: int = 0
var _derelict_timer: float = 0.0

## [material] es la familia de sonido dominante entre lo que se llevo por delante: un impacto
## es un solo golpe, asi que no puede sonar a madera y a piedra a la vez.
signal blocks_destroyed(world_pos: Vector3, count: int, material: StringName)

## Bloques a los que el estruendo del impacto ya suena a pleno. Por encima no crece: un embiste
## que arranca medio casco no puede sonar diez veces mas que uno que arranca veinte bloques.
const IMPACT_LOUD_BLOCKS := 40.0


## Estruendo del impacto. Cuelga de blocks_destroyed y no de cada baja de bloque porque esa señal
## ya viene agregada: un choque es UN sonido, no doscientos.
## Estruendo de un boquete, venga de este casco o de la victima estatica.
func _play_impact(world_pos: Vector3, count: int, destroyed_blocks: Array) -> void:
	_on_blocks_destroyed(world_pos, count, SurfaceAudio.dominant_family(destroyed_blocks))


func _on_blocks_destroyed(world_pos: Vector3, count: int, material: StringName) -> void:
	var loudness := clampf(float(count) / IMPACT_LOUD_BLOCKS, 0.0, 1.0)
	AudioManager.play_material(&"block_impact", material, world_pos,
		{"volume_offset_db": lerpf(-12.0, 0.0, loudness)})


func on_block_removed(_grid_pos: Vector3i, _grid: GridBase = null) -> void:
	mark_points_dirty()
	# Solo quitar bloques puede partir el casco; colocarlos únicamente puede unir piezas.
	_split_dirty = true
	_split_debounce = SPLIT_DEBOUNCE
	if get_block_count() <= 1:
		_retire_if_leftover.call_deferred(false)

func on_block_placed(_grid_pos: Vector3i, _block_id: int, _grid: GridBase = null) -> void:
	mark_points_dirty()

func mark_points_dirty() -> void:
	_recalc_boxes = true
	_interior_dirty = true
	_interior_debounce = INTERIOR_DEBOUNCE

## Reconstruye las cajas de volumen del casco desde los colliders del body: cajas fusionadas
## de cubos tal cual, rampas/esquinas como caja de su celda a medio volumen. En arrays
## empaquetados paralelos con la flotabilidad del material: solo madera aporta empuje,
## pero todas las colisiones sumergidas ofrecen resistencia al agua.
func _recalculate_buoyancy_boxes() -> void:
	_recalc_boxes = false
	_hull_version += 1
	_box_pos.clear()
	_box_half.clear()
	_box_vol.clear()
	_box_buoyant.clear()
	_aggregate_box = {}
	_flood_capacity = 0.0

	var aabb := AABB()
	var first := true
	var total_volume := 0.0

	for child in get_children():
		if not (child is CollisionShape3D) or child.is_queued_for_deletion():
			continue
		var col := child as CollisionShape3D

		var half: Vector3
		var volume: float
		if col.shape is BoxShape3D:
			half = (col.shape as BoxShape3D).size * 0.5
			volume = half.x * half.y * half.z * 8.0
		else:
			half = Vector3.ONE * 0.5 * col.scale.x
			var factor := float(col.shape.get_meta("naval_volume", 0.5))
			volume = col.scale.x * col.scale.x * col.scale.x * factor

		var pos: Vector3 = col.transform.origin
		_box_pos.append(pos)
		_box_half.append(half)
		_box_vol.append(volume)
		_box_buoyant.append(1 if col.get_meta("buoyant", false) else 0)
		total_volume += volume

		if first:
			aabb = AABB(pos - half, half * 2.0)
			first = false
		else:
			aabb = aabb.expand(pos - half)
			aabb = aabb.expand(pos + half)

	if _box_vol.is_empty():
		return

	_aggregate_box = {"pos": aabb.get_center(), "half": aabb.size * 0.5, "volume": total_volume}
	_build_lod_boxes(aabb)
	_drag_length_sq = maxf(1.0, (aabb.size * 0.5).length_squared())
	_wave_filter_length = maxf(aabb.size.x, aabb.size.z) * wave_filter

	# Capacidad provisional (AABB − bloques); el análisis la sustituye por el volumen real.
	var box_volume := aabb.size.x * aabb.size.y * aabb.size.z
	_flood_capacity = maxf((box_volume - total_volume) * flood_capacity_factor, 0.0)


## Agrega el casco en celdas del AABB (franjas de manga y de eslora por capas de altura) para el LOD
## lejano. Cada celda guarda su volumen real y su centroide ponderado, así que el reparto del empuje
## sigue al del volumen de madera. Las capas hacen falta: con solo cuadrantes, cada caja iba de la
## quilla a lo más alto de la obra muerta y, centrada en el centroide, bajaba metros por debajo de la
## quilla. El casco flotaba un metro más alto, con el centro de carena hundido bajo el de masas, y
## era inestable adrizado: de lejos se tumbaba solo y, al volver, la flotación completa lo acababa de
## volcar. Las cuatro franjas de manga separan las bandas del centro, que es lo que da el par
## adrizante de un casco hueco; con dos, la curva de estabilidad salía el doble de dura.
func _build_lod_boxes(aabb: AABB) -> void:
	var counts := Vector3i(LOD_BEAM_BINS,
		clampi(ceili(aabb.size.y / LOD_LAYER - 0.001), 1, LOD_MAX_LAYERS), LOD_LENGTH_BINS)
	var step := (aabb.size / Vector3(counts)).max(Vector3.ONE * 0.0001)
	# Por celda, madera y lastre aparte (el LOD no mezcla sus centros de empuje):
	# [volumen, centroide ponderado, mínimo, máximo].
	var cells := {}

	# Las cajas vienen fusionadas y muchas cruzan varias celdas: cada una se reparte por solape, no
	# por dónde caiga su centro, o una sola caja que abarque toda la manga descentraría el empuje.
	for i in _box_vol.size():
		var lo: Vector3 = _box_pos[i] - _box_half[i]
		var hi: Vector3 = _box_pos[i] + _box_half[i]
		var spans_x := _bin_spans(lo.x, hi.x, aabb.position.x, step.x, counts.x)
		var spans_y := _bin_spans(lo.y, hi.y, aabb.position.y, step.y, counts.y)
		var spans_z := _bin_spans(lo.z, hi.z, aabb.position.z, step.z, counts.z)
		for sx: Vector3 in spans_x:
			for sy: Vector3 in spans_y:
				for sz: Vector3 in spans_z:
					var frac := Vector3(sx.z, sy.z, sz.z)
					var part_vol: float = _box_vol[i] * frac.x * frac.y * frac.z
					if part_vol <= 0.0:
						continue
					var key := ((int(sz.x) * counts.y + int(sy.x)) * counts.x + int(sx.x)) * 2 \
						+ _box_buoyant[i]
					var part_lo := Vector3(sx.y, sy.y, sz.y)
					var part_hi := part_lo + frac * (hi - lo)
					var cell: Array = cells.get(key, [])
					if cell.is_empty():
						cell = [0.0, Vector3.ZERO, part_lo, part_hi]
						cells[key] = cell
					cell[0] += part_vol
					cell[1] += (part_lo + part_hi) * 0.5 * part_vol
					cell[2] = (cell[2] as Vector3).min(part_lo)
					cell[3] = (cell[3] as Vector3).max(part_hi)

	_agg_pos.clear()
	_agg_half.clear()
	_agg_vol.clear()
	_agg_buoyant.clear()

	for key: int in cells:
		var cell: Array = cells[key]
		var vol: float = cell[0]
		var centroid: Vector3 = (cell[1] as Vector3) / vol
		# Semiejes medidos desde el centroide y no desde el centro geométrico: la caja debe
		# quedar centrada donde está el volumen, que es lo que moja el agua primero.
		var lo: Vector3 = cell[2]
		var hi: Vector3 = cell[3]
		var half := (hi - centroid).max(centroid - lo).max(Vector3.ONE * 0.05)

		_agg_pos.append(centroid)
		_agg_half.append(half)
		_agg_vol.append(vol)
		_agg_buoyant.append(key & 1)

	# Un casco de pocas cajas tiene más celdas que cajas: de lejos flota igual que de cerca.
	if _agg_vol.size() >= _box_vol.size():
		_agg_pos = _box_pos.duplicate()
		_agg_half = _box_half.duplicate()
		_agg_vol = _box_vol.duplicate()
		_agg_buoyant = _box_buoyant.duplicate()


## Trozos de [lo, hi] en las celdas de un eje que empieza en origin con celdas de step: por trozo,
## (índice de celda, inicio, fracción de la longitud que se lleva).
static func _bin_spans(lo: float, hi: float, origin: float, step: float, count: int) -> Array[Vector3]:
	var length := maxf(hi - lo, 0.0001)
	var spans: Array[Vector3] = []
	var first := clampi(floori((lo - origin) / step), 0, count - 1)
	var last := clampi(ceili((hi - origin) / step) - 1, 0, count - 1)
	for k in range(first, last + 1):
		# La primera y la última celda se abren hasta los extremos del AABB: el redondeo no deja
		# fuera ni un trozo de caja.
		var a := lo if k == first else maxf(lo, origin + k * step)
		var b := hi if k == last else minf(hi, origin + (k + 1) * step)
		if b > a:
			spans.append(Vector3(k, a, (b - a) / length))
	return spans


## Lanza el análisis de compartimentos en un worker thread con debounce de ediciones.
func _process_interior_analysis(delta: float) -> void:
	if _analysis_running or not _interior_dirty:
		return
	_interior_debounce -= delta
	if _interior_debounce > 0.0:
		return
	_interior_dirty = false
	_analysis_running = true

	var grids_data: Array = []
	for grid in _grids:
		# El analizador necesita saber qué celdas son de bloque parcial (slope, corner): su
		# medio hueco es aire del camarote y la máscara del agua tiene que taparlo.
		# Las celdas navales llevan además su geometría, copiada: el worker no debe leer la info viva.
		var blocks: Dictionary = grid.get_all_blocks()
		var cells: Array = blocks.keys()
		var full: Array[bool] = []
		var shapes: Array = []
		full.resize(cells.size())
		shapes.resize(cells.size())
		for i in cells.size():
			var info: Dictionary = blocks[cells[i]]
			full[i] = ChunkMeshBuilder._is_solid(info["block_id"])
			if not full[i] and info.has("naval_shape"):
				shapes[i] = {"block_id": info["block_id"], "naval_shape": info["naval_shape"],
					"rotation_basis": info.get("rotation_basis", Basis.IDENTITY),
					"mirrored": info.get("mirrored", false), "mirror_axis": info.get("mirror_axis", -1)}
		grids_data.append({
			"cells": cells,
			"full": full,
			"shapes": shapes,
			"cell_size": grid.cell_size,
		})
	_analysis_task_id = WorkerThreadPool.add_task(
		_run_interior_analysis.bind(grids_data), false, "ShipInteriorAnalysis")


## Al liberarse (p. ej. al cargar partida, que recrea los barcos) espera a sus tareas: el worker
## llamaba después a call_deferred sobre el body ya liberado.
func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE:
		return
	if _analysis_task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_analysis_task_id)
		_analysis_task_id = -1
	if _split_task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_split_task_id)
		_split_task_id = -1


## Cuerpo de la tarea en el worker thread; el resultado se aplica en el main thread.
func _run_interior_analysis(grids_data: Array) -> void:
	if _shape_cache.size() > 20000:
		_shape_cache.clear()
	var result := ShipInteriorAnalyzer.analyze(grids_data, _shape_cache)
	call_deferred("_apply_interior_analysis", result)


## Aplica el resultado del análisis: compartimentos, capacidad real y flags de inundación
## (inmediatos: GridManager puede empujar la máscara antes del siguiente frame de física).
func _apply_interior_analysis(result: Array) -> void:
	if _analysis_task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_analysis_task_id)
		_analysis_task_id = -1
	_analysis_running = false

	# Cambiar la resolución de la rejilla fina invalida la identidad de celdas entre análisis.
	var finest: float = result[0]["cell_size"] if not result.is_empty() else 0.0
	if finest != _interior_cell_size:
		_breached_comps.clear()
	_interior_cell_size = finest

	# Compartimento previo cuyas celdas pasaron a ser exteriores = PERFORADO: conserva su
	# geometría congelada y su volumen bajo el mar pesa como agua embarcada (sin esto, un
	# casco acribillado pierde sus compartimentos y flota como un corcho). Al resellarlo,
	# el reanálisis vuelve a solapar sus celdas y lo recupera como compartimento seco.
	var still_breached: Array = []
	for old: Dictionary in _compartments + _breached_comps:
		if _find_overlapping_comp(old, result).is_empty():
			still_breached.append(old)
	_breached_comps = still_breached

	_compartments = result
	_flood_dirty = true
	_dry_boxes_dirty = true

	var total := 0.0
	for comp: Dictionary in _compartments:
		total += comp["volume"]
	if total > 0.0:
		_flood_capacity = total * flood_capacity_factor

	if planet_node and planet_node.planet.has_water:
		var planet_pos: Vector3 = planet_node.global_pos
		var base_r: float = planet_node.planet.radius - planet_node.planet.water_radius
		for comp: Dictionary in _compartments:
			comp["flooded"] = _is_comp_flooded(comp, planet_pos, base_r)


## Lanza el análisis de componentes conexas si hubo bajas de bloques y ya pasó el debounce.
func _process_split_analysis(delta: float) -> void:
	if _split_running or not _split_dirty:
		return
	_split_debounce -= delta
	if _split_debounce > 0.0:
		return
	_split_dirty = false
	_split_running = true

	_split_grids = _grids.duplicate()
	_split_versions.resize(_split_grids.size())
	var grids_data: Array = []
	for i in _split_grids.size():
		var grid = _split_grids[i]
		_split_versions[i] = grid.edit_version
		grids_data.append({
			"cells": grid.get_all_blocks().keys(),
			"cell_size": grid.cell_size,
		})
	_split_task_id = WorkerThreadPool.add_task(
		_run_split_analysis.bind(grids_data), false, "GridSplitAnalysis")


func _run_split_analysis(grids_data: Array) -> void:
	var result := GridSplitAnalyzer.analyze(grids_data)
	call_deferred("_apply_split", result)


## Reparte las piezas desprendidas en cuerpos nuevos. La mayor se queda con este body —y con
## el control del jugador, si lo había—; las demás se llevan sus bloques y props a uno propio.
func _apply_split(pieces: Array) -> void:
	if _split_task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_split_task_id)
		_split_task_id = -1
	_split_running = false

	if pieces.size() <= 1 or not is_inside_tree():
		return

	# El casco pudo cambiar entre el lanzamiento del análisis y ahora (otro impacto, el jugador
	# construyendo). Repartir con datos viejos dejaría bloques fantasma, así que se reintenta.
	if not _pieces_still_valid():
		_split_dirty = true
		_split_debounce = SPLIT_DEBOUNCE
		return

	var old_lin := linear_velocity
	var old_ang := angular_velocity
	var whole_centroid := _combined_centroid(pieces)

	for i in range(1, pieces.size()):
		var piece: Dictionary = pieces[i]
		if int(piece["count"]) < SPLIT_MIN_BLOCKS:
			_dissolve_piece(piece)
		else:
			_spawn_piece(piece, whole_centroid, old_lin, old_ang)

	# El centro de masas de lo que queda también se ha movido.
	var kept: Vector3 = pieces[0]["centroid"]
	linear_velocity = old_lin + old_ang.cross(global_transform.basis * (kept - whole_centroid))
	angular_velocity = old_ang
	_impact_cooldown = IMPACT_COOLDOWN_FRAMES

	# Las bajas de los detach_block acaban de re-marcar el análisis; las piezas ya son conexas.
	_split_dirty = false
	_retire_if_leftover.call_deferred(true)


## True si el reparto sigue siendo aplicable. Basta comparar la versión de edición de cada grid:
## si ninguna cambió desde que se lanzó el análisis, los bloques son exactamente los mismos.
## Recorrer celda a celda daba lo mismo y costaba O(bloques) en el frame del corte.
func _pieces_still_valid() -> bool:
	if _split_grids.size() != _split_versions.size():
		return false
	for i in _split_grids.size():
		var grid = _split_grids[i]
		if not _grids.has(grid) or grid.edit_version != _split_versions[i]:
			return false
	return true


## Centroide del conjunto, combinando los que cada pieza ya trae calculados del worker.
static func _combined_centroid(pieces: Array) -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for piece: Dictionary in pieces:
		var n: int = piece["count"]
		sum += (piece["centroid"] as Vector3) * float(n)
		count += n
	return sum / maxf(float(count), 1.0)


## Piezas demasiado pequeñas para un cuerpo propio: se borran y se van en cascotes.
func _dissolve_piece(piece: Dictionary) -> void:
	var world_pos := global_position
	for group: Dictionary in piece["groups"]:
		var grid = _split_grids[group["grid_index"]]
		grid.begin_batch_edit()
		for cell: Vector3i in group["cells"]:
			world_pos = grid.grid_to_world(cell)
			grid.remove_block(cell)
		grid.end_batch_edit()

	var up := Vector3.UP
	if planet_node:
		up = (world_pos - planet_node.global_pos).normalized()
	BlockDebris.burst(self, world_pos, up, int(piece["count"]))


## Traslada los bloques y props de una pieza a un DynamicGridBody nuevo, colocado en el mismo
## transform que este: así las coordenadas de grid se conservan tal cual y basta re-emparentar
## los nodos de colisión conservando su transform global.
func _spawn_piece(piece: Dictionary, whole_centroid: Vector3, old_lin: Vector3, old_ang: Vector3) -> void:
	var body_id := GridManager.generate_grid_id()

	var body := DynamicGridBody.new()
	body.name = "DynGrid_%s" % body_id
	body.planet_node = planet_node
	body.movement_type = movement_type
	body.damage_enabled = damage_enabled
	body.spawned_from_split = true
	body.mass = MIN_MASS
	body.gravity_scale = 0.0
	body.set_meta("grid_id", body_id)
	get_tree().current_scene.add_child(body)
	body.global_transform = global_transform

	var owns_body := true
	for group: Dictionary in piece["groups"]:
		var source = _split_grids[group["grid_index"]]

		var piece_grid := DynamicPlanetGrid.new()
		piece_grid.grid_id = body_id if owns_body else GridManager.generate_grid_id()
		piece_grid.body_id = body_id
		piece_grid.planet_node = planet_node
		piece_grid.cell_size = source.cell_size
		piece_grid.mesh_materials = source.mesh_materials.duplicate()
		piece_grid.source_blueprint = source.source_blueprint.duplicate()
		piece_grid._body = body
		piece_grid._owns_body = owns_body
		owns_body = false

		var moving: Dictionary = {}
		for cell: Vector3i in group["cells"]:
			moving[cell] = true

		source.begin_batch_edit()
		piece_grid.begin_batch_edit()

		for key: String in source.get_prop_keys_in_cells(moving):
			var prop_info : Dictionary = source.detach_prop(key)
			var prop_node: Node3D = prop_info["node"]
			if prop_node and is_instance_valid(prop_node):
				prop_node.reparent(body, true)
				prop_node.set_meta("grid_id", piece_grid.grid_id)
			piece_grid.attach_prop(key, prop_info)

		for cell: Vector3i in group["cells"]:
			var info : Dictionary = source.detach_block(cell)
			if info.is_empty():
				continue
			var node: Node3D = info["node"]
			if node and is_instance_valid(node):
				node.reparent(body, true)
				node.set_meta("grid_id", piece_grid.grid_id)
			piece_grid.attach_block(cell, info)

		piece_grid.end_batch_edit()
		source.end_batch_edit()

		GridManager.register_runtime_grid(piece_grid, planet_node)
		body.register_grid(piece_grid)
		piece_grid.block_placed.connect(body.on_block_placed.bind(piece_grid))
		piece_grid.block_removed.connect(body.on_block_removed.bind(piece_grid))

	body.update_mass_from_grids()

	# Velocidad del sólido rígido en el centroide de la pieza, con la rotación del original.
	var piece_centroid: Vector3 = piece["centroid"]
	var arm := global_transform.basis * (piece_centroid - whole_centroid)
	body.linear_velocity = old_lin + old_ang.cross(arm)
	body.angular_velocity = old_ang
	body._impact_cooldown = IMPACT_COOLDOWN_FRAMES
	if body.is_loose_debris(DERELICT_MAX_BLOCKS):
		body.fade_out()

func _ready() -> void:
	collision_layer = 3
	collision_mask = 1
	if movement_type == MovementType.BOAT:
		# La resistencia ya se calcula contra el agua, por ejes. El damping global del
		# motor frenaría además contra el mundo y dominaría el avance de los veleros.
		linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		linear_damp = 0.0
		angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		angular_damp = 0.0
	# Dormido ignoraría las fuerzas custom (flotación, gravedad planetaria, inundación).
	can_sleep = false
	# Sin esto get_contact_count() devuelve siempre 0 y no hay detección de impactos.
	contact_monitor = true
	max_contacts_reported = MAX_CONTACTS_REPORTED
	add_to_group("floating_origin")
	blocks_destroyed.connect(_on_blocks_destroyed)
	add_to_group(GROUP)
	_setup_water_sampler()
	BlockDebris.prewarm(self)

func _setup_water_sampler() -> void:
	if not planet_node:
		return
	if not planet_node.planet.has_water:
		return
	_water_sampler = WaterHeightSampler.new()
	add_child(_water_sampler)
	var mat: ShaderMaterial = planet_node.water_sphere.mesh_manager.default_material as ShaderMaterial
	if mat:
		_water_sampler.setup(mat, planet_node.world_map)

func register_grid(grid) -> void:
	if not _grids.has(grid):
		_grids.append(grid)
		grid.props_changed.connect(_mark_sails_dirty)
	_mark_sails_dirty()
	mark_points_dirty()

func unregister_grid(grid) -> void:
	_grids.erase(grid)
	if grid.props_changed.is_connected(_mark_sails_dirty):
		grid.props_changed.disconnect(_mark_sails_dirty)
	_mark_sails_dirty()
	update_mass_from_grids()
	mark_points_dirty()


func _mark_sails_dirty() -> void:
	_sails_dirty = true


func refresh_sails() -> void:
	if _sails_dirty:
		sailing.rebuild(_grids)
		_sails_dirty = false

## Bloques de todas las grids del body.
func get_block_count() -> int:
	var total := 0
	for grid in _grids:
		total += grid.get_block_count()
	return total


func get_prop_count() -> int:
	var total := 0
	for grid in _grids:
		total += grid._props.size()
	return total


func is_fading() -> bool:
	return _fading


## True si el cuerpo es un pedazo que no merece quedarse en el mundo: como mucho [max_blocks]
## bloques, sin nadie al mando y sin props (un cofre o un banco no se pierden con su trozo).
func is_loose_debris(max_blocks: int) -> bool:
	return not _is_being_controlled and get_block_count() <= max_blocks and get_prop_count() == 0


## Retira el pedazo desvaneciéndolo: sigue cayendo o flotando mientras se transparenta, y al
## acabar se borra con sus grids. Mientras tanto no se guarda en la partida.
func fade_out() -> void:
	if _fading or not is_inside_tree() or is_queued_for_deletion():
		return
	_fading = true
	if get_block_count() == 0:
		_remove_from_world()
		return
	# Un pedazo recién partido puede tener aún la malla en un hilo: sin ella no se desvanecería.
	ChunkMeshJobs.flush()
	_fade_meshes = find_children("*", "GeometryInstance3D", true, false)
	var tween := create_tween()
	tween.tween_method(_set_fade, 0.0, 1.0, DEBRIS_FADE_TIME)
	tween.tween_callback(_remove_from_world)


func _set_fade(amount: float) -> void:
	for mesh in _fade_meshes:
		if is_instance_valid(mesh):
			(mesh as GeometryInstance3D).transparency = amount


## Quitar sus grids del GridManager libera ya el cuerpo, porque la que lo posee hace queue_free()
## al limpiarse.
func _remove_from_world() -> void:
	for grid in _grids.duplicate():
		GridManager.remove_grid(grid.grid_id)
	if is_instance_valid(self) and not is_queued_for_deletion():
		queue_free()


## Tras perder bloques: un cuerpo vacío se borra, y uno que un golpe o una rotura ha dejado en
## menos de SPLIT_MIN_BLOCKS se desvanece. Va diferido para ver el casco ya asentado: un cambio
## que quita y repone bloques en la misma llamada no cuenta.
func _retire_if_leftover(after_damage: bool) -> void:
	if _fading or not is_inside_tree() or is_queued_for_deletion() or _is_being_controlled:
		return
	if get_prop_count() > 0:
		return
	var count := get_block_count()
	if count == 0 or (after_damage and count < SPLIT_MIN_BLOCKS):
		fade_out()


## Cuenta el tiempo que un resto lleva cumpliendo las condiciones de retirada y lo elimina al
## agotarlo. Devuelve true si el cuerpo se ha ido, para que el llamante no siga simulándolo.
func _update_derelict(delta: float) -> bool:
	if not spawned_from_split or _is_being_controlled:
		return false

	var settled := linear_velocity.length_squared() < DERELICT_SPEED * DERELICT_SPEED \
		and angular_velocity.length_squared() < DERELICT_SPEED * DERELICT_SPEED

	var far := true
	var camera := get_viewport().get_camera_3d()
	if camera:
		far = camera.global_position.distance_squared_to(global_position) > DERELICT_DISTANCE * DERELICT_DISTANCE

	if not (settled and far) or get_block_count() > DERELICT_MAX_BLOCKS:
		_derelict_timer = 0.0
		return false

	_derelict_timer += delta
	if _derelict_timer < DERELICT_SETTLE_TIME:
		return false

	_despawn_as_derelict()
	return true


## Estado de la retirada de restos, para el comando de consola 'derelicts'. Son cinco condiciones
## y desde fuera son indistinguibles: un resto que no se va puede estar fallando cualquiera.
func get_derelict_state() -> Dictionary:
	var dist := -1.0
	var camera := get_viewport().get_camera_3d()
	if camera:
		dist = camera.global_position.distance_to(global_position)
	return {
		"from_split": spawned_from_split,
		"controlled": _is_being_controlled,
		"blocks": get_block_count(),
		"speed": linear_velocity.length(),
		"spin": angular_velocity.length(),
		"distance": dist,
		"timer": _derelict_timer,
	}


## Retira el resto del mundo. Quitar sus grids del GridManager libera ya el cuerpo, porque la
## que lo posee hace queue_free() al limpiarse.
func _despawn_as_derelict() -> void:
	var up := Vector3.UP
	if planet_node:
		up = (global_position - planet_node.global_pos).normalized()
	BlockDebris.burst(self, global_position, up, get_block_count())

	_remove_from_world()


## Masa de TODAS las grids (multi-size), con el material y volumen de cada bloque.
func update_mass_from_grids() -> void:
	var total_mass := 0.0
	for grid in _grids:
		total_mass += grid.get_total_mass()
	mass = maxf(MIN_MASS, total_mass)


func _handle_input(delta: float) -> void:
	if not _is_being_controlled:
		return

	match movement_type:
		MovementType.BOAT:
			pass # PlayerSailing gobierna; las fuerzas se calculan incluso sin tripulante.
		MovementType.LAND_VEHICLE:
			_handle_land_input(delta)
		MovementType.SPACESHIP:
			_handle_spaceship_input(delta)

## Sin implementar: movimiento de vehículo terrestre.
func _handle_land_input(_delta: float) -> void:
	pass

## Sin implementar: movimiento de nave espacial.
func _handle_spaceship_input(_delta: float) -> void:
	pass


## Detecta el impacto del paso y guarda la velocidad para el siguiente. La medida usa la
## velocidad ANTERIOR: cuando _integrate_forces corre, el solver ya ha absorbido el choque y la
## velocidad actual de un golpe seco es casi cero.
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var t0 := Time.get_ticks_usec()
	if _impact_cooldown > 0:
		_impact_cooldown -= 1
	elif damage_enabled:
		_detect_impact(state)
	_limit_rise(state)
	_prev_lin_vel = state.linear_velocity
	_prev_ang_vel = state.angular_velocity
	_contacts = state.get_contact_count()
	_forces_sum += Time.get_ticks_usec() - t0


## Recorta la subida a MAX_RISE_SPEED y avisa una vez por despegue de con qué estaba en contacto.
func _limit_rise(state: PhysicsDirectBodyState3D) -> void:
	if planet_node == null or not is_instance_valid(planet_node):
		return
	var up: Vector3 = (state.transform.origin - planet_node.global_pos).normalized()
	var v := state.linear_velocity
	var rise := v.dot(up)
	if rise <= MAX_RISE_SPEED:
		_rise_clamped = false
		return
	state.linear_velocity = v - up * (rise - MAX_RISE_SPEED)
	if _rise_clamped:
		return
	_rise_clamped = true
	var touching: PackedStringArray = []
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i) as Node
		var label := String(other.name) if other != null else "?"
		if not touching.has(label):
			touching.append(label)
	push_warning("[%s] salía despedido hacia arriba a %.1f m/s (recortado a %.0f). Tocaba: %s" % [
		name, rise, MAX_RISE_SPEED, ", ".join(touching) if not touching.is_empty() else "nada"])


func set_far_frozen(value: bool) -> void:
	if value == far_frozen or (value and _is_being_controlled):
		return
	far_frozen = value
	if value:
		_frozen_linear = linear_velocity
		_frozen_angular = angular_velocity
		freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		freeze = true
		set_physics_process(false)
		return
	freeze = false
	set_physics_process(true)
	linear_velocity = _frozen_linear
	angular_velocity = _frozen_angular
	# El salto de velocidad al soltarlo no es un choque.
	_prev_lin_vel = _frozen_linear
	_prev_ang_vel = _frozen_angular
	_impact_cooldown = IMPACT_COOLDOWN_FRAMES


## Lo medido desde la lectura anterior, y vuelta a empezar: {sum, max, ticks, forces, contacts,
## sections}, en µs.
func take_cost_sample() -> Dictionary:
	var sample := {"sum": _cost_sum, "max": _cost_max, "ticks": _cost_ticks, "forces": _forces_sum,
		"contacts": _contacts, "sections": _sections}
	_cost_sum = 0
	_cost_max = 0
	_cost_ticks = 0
	_forces_sum = 0
	_sections = {}
	return sample


## Cierra la parte del tick que acaba de terminar: lo que ha pasado desde la anterior va a [label].
func _section(label: StringName) -> void:
	var now := Time.get_ticks_usec()
	_sections[label] = int(_sections.get(label, 0)) + now - _section_at
	_section_at = now


## Busca el contacto más violento del paso y, si supera el umbral, encola la destrucción.
func _detect_impact(state: PhysicsDirectBodyState3D) -> void:
	var contacts := state.get_contact_count()
	if contacts == 0:
		return

	var com := state.transform.origin + state.center_of_mass
	var best_speed := 0.0
	var best_pos := Vector3.ZERO
	var best_other: Object = null

	for i in contacts:
		# Un personaje es kinemático: el solver lo trata como inmóvil y la energía saldría de la masa
		# del CASCO, así que un jugador quieto sobre cubierta abriría un boquete a su alrededor.
		var other := state.get_contact_collider_object(i)
		if other is CharacterBody3D:
			continue
		var pos := state.get_contact_collider_position(i)
		var arm := pos - com
		if arm.length_squared() < 0.0001:
			continue
		# Cierre = velocidad del punto de contacto contra el obstáculo, sobre la normal. El signo de
		# la normal reportada depende de quién sea el cuerpo local, así que se orienta hacia fuera
		# del centro de masas: medida convención-independiente que da ~0 en un casco solo apoyado.
		# (Sobre el brazo en vez de la normal, el término ω × r se anularía por construcción y la
		# rotación no contaría.)
		var normal := state.get_contact_local_normal(i)
		if normal.dot(arm) < 0.0:
			normal = -normal
		var vel: Vector3 = _prev_lin_vel + _prev_ang_vel.cross(arm)
		var rel: Vector3 = vel - state.get_contact_collider_velocity_at_position(i)
		var closing := rel.dot(normal)
		if closing > best_speed:
			best_speed = closing
			best_pos = pos
			best_other = other

	if best_speed <= IMPACT_MIN_SPEED:
		return

	# Solo el excedente sobre el umbral cuenta, para que un golpe justo en el límite no rompa nada.
	var excess := best_speed - IMPACT_MIN_SPEED
	var effective_mass := minf(mass, IMPACT_MAX_EFFECTIVE_MASS)
	# Contra un cuerpo suelto que no es otro casco (un témpano) cuenta la masa reducida: un trozo
	# de hielo de una tonelada sale despedido y apenas raya el casco, una placa de cientos cierra
	# el paso como una roca. Entre cascos se queda como estaba (cada uno mide su propio golpe).
	if best_other is RigidBody3D and not (best_other is DynamicGridBody):
		var other_mass := (best_other as RigidBody3D).mass
		effective_mass = effective_mass * other_mass / (effective_mass + other_mass)
	var energy := 0.5 * effective_mass * excess * excess * IMPACT_ENERGY_FACTOR
	_impact_cooldown = IMPACT_COOLDOWN_FRAMES
	# Editar la grid libera CollisionShape3D del propio body mientras el servidor está pisando: diferido.
	call_deferred("_apply_impact", best_pos, energy, _victim_grid_id(best_other),
		best_other.get_instance_id() if best_other is Node and best_other.has_method("ram_damage") else 0)


## Id de la grid ESTÁTICA golpeada, o "" si no lo es. Si la víctima es otro DynamicGridBody se
## devuelve "" a propósito: ese cuerpo detecta el choque en su propio _integrate_forces, y
## dañarlo también desde aquí sería contarlo dos veces.
func _victim_grid_id(other: Object) -> String:
	if not (other is Node) or other is DynamicGridBody:
		return ""
	var node := other as Node
	return str(node.get_meta("grid_id")) if node.has_meta("grid_id") else ""


## Reparte la energía del impacto entre las grids del body (multi-size), con un solo rebuild por
## grid, y lanza los escombros. Se llama diferido desde _detect_impact. `rammed_id`: id de lo
## golpeado si sabe encajar un embiste (ram_damage: rocas, témpanos), que se lleva la misma parte
## que una grid. Va por id porque en el diferido puede haber desaparecido ya.
func _apply_impact(world_pos: Vector3, energy: float, victim_grid_id: String = "",
		rammed_id: int = 0) -> void:
	if not is_inside_tree():
		return
	_damage_static_victim(world_pos, energy, victim_grid_id)
	var rammed := instance_from_id(rammed_id) as Node if rammed_id != 0 else null
	if rammed != null and rammed.is_inside_tree():
		rammed.ram_damage(energy * IMPACT_VICTIM_SHARE, world_pos, self)
	apply_damage_at(world_pos, energy)


## Abre un boquete en este casco desde fuera del sistema de colisiones —un proyectil, por ejemplo,
## que no genera contacto que _integrate_forces pueda ver—. Devuelve los bloques destruidos.
func apply_damage_at(world_pos: Vector3, energy: float, radius_meters: float = 0.0) -> int:
	if not is_inside_tree():
		return 0

	var destroyed := 0
	var damaged := 0
	var budget := energy
	var debris_cell := 1.0
	var all_destroyed: Array = []

	for grid in _grids:
		if budget <= 0.0:
			break
		grid.begin_batch_edit()
		var result: Dictionary = grid.damage_sphere(world_pos, budget, radius_meters)
		grid.end_batch_edit()
		budget -= result["spent"]
		var hit_blocks: Array = result["destroyed"]
		var hit: int = hit_blocks.size()
		damaged += int(result.get("damaged", 0))
		if hit > 0:
			destroyed += hit
			debris_cell = grid.cell_size
			all_destroyed.append_array(hit_blocks)

	# Un golpe que solo mella también tiene que verse, o el jugador no sabe que está haciendo algo.
	if destroyed == 0:
		if damaged > 0:
			var up_chip := Vector3.UP
			if planet_node:
				up_chip = (world_pos - planet_node.global_pos).normalized()
			BlockDebris.burst(self, world_pos, up_chip, 1, debris_cell)
		return 0

	# La masa y las cajas de flotación ya las invalida block_removed; aquí solo el efecto.
	var up := Vector3.UP
	if planet_node:
		up = (global_position - planet_node.global_pos).normalized()
	BlockDebris.burst(self, world_pos, up, destroyed, debris_cell)
	blocks_destroyed.emit(world_pos, destroyed, SurfaceAudio.dominant_family(all_destroyed))
	_retire_if_leftover.call_deferred(true)
	return destroyed


## Abre el boquete en la estructura estática golpeada. El reparto no conserva energía a propósito:
## cada lado gasta su presupuesto contra su propia dureza, que es mucho más fácil de tunear que
## un reparto físico. Quitarle bloques dispara además su revisión de derrumbe.
func _damage_static_victim(world_pos: Vector3, energy: float, victim_grid_id: String) -> void:
	if victim_grid_id == "":
		return
	var victim := GridManager.get_grid(victim_grid_id)
	if not (victim is PlanetGrid):
		return

	victim.begin_batch_edit()
	var result: Dictionary = victim.damage_sphere(world_pos, energy * IMPACT_VICTIM_SHARE)
	victim.end_batch_edit()

	var count: int = (result["destroyed"] as Array).size()
	if count == 0:
		return

	var up := Vector3.UP
	if planet_node:
		up = (world_pos - planet_node.global_pos).normalized()
	BlockDebris.burst(self, world_pos, up, count, victim.cell_size)
	_play_impact(world_pos, count, result["destroyed"])


## Media anchura (m) hasta la que un cuerpo cuenta como resto suelto y no como casco.
const SMALL_HULL_HALF := 1.0
## Cada cuántos ticks renueva su única sonda de ola un resto suelto.
const SMALL_HULL_WAVE_STRIDE := 3
var _small_wave_tick := 0
var _small_wave_h := 0.0
var _small_wave_flow := Vector3.ZERO
var _probe_cache_h := PackedFloat32Array()
var _probe_cache_flow := PackedVector3Array()
var _probe_phase := 0


func _physics_process(delta: float) -> void:
	var _t0 := Time.get_ticks_usec()
	_section_at = _t0
	_physics_step(delta)
	var cost := Time.get_ticks_usec() - _t0
	_cost_sum += cost
	_cost_max = maxi(_cost_max, cost)
	_cost_ticks += 1
	# El coste se suma entre todos los cuerpos vivos: la partida 'grids:fisica' del volcado de
	# picos es el total de la flota, no el de este casco.
	DebugStats.report_cost(&"grids:fisica", cost)


func _physics_step(delta: float) -> void:
	if not planet_node or not is_inside_tree():
		return

	var gone := _update_derelict(delta)
	if profile_sections: _section(&"derelicto")
	if gone:
		return

	_handle_input(delta)
	if profile_sections: _section(&"controles")
	_process_interior_analysis(delta)
	if profile_sections: _section(&"interior")
	_process_split_analysis(delta)
	if profile_sections: _section(&"rotura")
	last_displaced_mass = 0.0
	last_water_flow = Vector3.ZERO
	last_wave_samples = 0

	var planet_pos: Vector3 = planet_node.global_pos
	var dir: Vector3 = (planet_pos - global_position).normalized()
	if dir.is_zero_approx():
		return
	var up: Vector3 = -dir
	var gravity: float = planet_node.gravity_strength
	var forward := global_basis.z.slide(up).normalized()
	refresh_sails()
	var sail_force := Vector3.ZERO
	if movement_type == MovementType.BOAT:
		var air: Vector3 = planet_node.get_wind_velocity(global_position) if planet_node.has_method("get_wind_velocity") else Vector3.ZERO
		sail_force = sailing.step(delta, air, linear_velocity, forward, up)
	sailing.rowing = false

	apply_central_force(dir * gravity * mass)
	_apply_anchor(up, delta)
	if profile_sections: _section(&"velas")

	if not planet_node.planet.has_water or not _water_sampler:
		return

	if _recalc_boxes:
		_recalculate_buoyancy_boxes()
	if profile_sections: _section(&"cajas")
	_update_oars()
	_update_anchor()

	if _box_vol.is_empty():
		return

	var base_water_radius: float = planet_node.planet.radius - planet_node.planet.water_radius
	var xf := global_transform
	if _above_wave_reach(xf, planet_pos, base_water_radius + _water_sampler.max_wave_height()) \
			or _inland_above_shore(xf, planet_pos, base_water_radius):
		# La gravedad y los contactos siguen activos. También se vacía el agua embarcada
		# y caduca la estela al sacar el casco del mar, sin resolver ninguna ola.
		_update_flooding(up, planet_pos, base_water_radius, gravity)
		_update_wake(0.0, up, planet_pos, base_water_radius, Vector3.ZERO)
		# Al volver al agua se sondea de nuevo en el primer tick en vez de usar una ola vieja.
		_small_wave_tick = 0
		_probe_cache_h.resize(0)
		if profile_sections: _section(&"fuera del agua")
		return

	var mat: ShaderMaterial = planet_node.water_sphere.mesh_manager.default_material as ShaderMaterial
	var water_time: float = WaterHeightSampler.get_water_time(mat)

	var pos_arr := _box_pos
	var half_arr := _box_half
	var vol_arr := _box_vol
	var buoyant_arr := _box_buoyant
	var camera := get_viewport().get_camera_3d()
	if camera and camera.global_position.distance_squared_to(global_position) > buoyancy_lod_distance * buoyancy_lod_distance:
		pos_arr = _agg_pos
		half_arr = _agg_half
		vol_arr = _agg_vol
		buoyant_arr = _agg_buoyant

	# La superficie bajo el casco es el plano que ajusta cuatro sondas, una por cuadrante. Muestrear
	# cada caja en su centro dejaba una caja fusionada larga sobre agua horizontal, y entonces la ola no
	# la cabeceaba ni la escoraba. El plano inclinado sí lo hace, y es lo que permite que la mar vuelque
	# un barco.
	var probe_center: Vector3 = _aggregate_box["pos"]
	var quarter: Vector3 = (_aggregate_box["half"] as Vector3) * 0.5
	var probe_pos := PackedVector3Array()
	var probe_h := PackedFloat32Array()
	var probe_flow := PackedVector3Array()
	probe_pos.resize(WAVE_PROBES)
	probe_h.resize(WAVE_PROBES)
	probe_flow.resize(WAVE_PROBES)
	last_wave_samples = WAVE_PROBES
	var plane_center := Vector3.ZERO
	var plane_h := 0.0
	var slope := Vector3.ZERO
	var half_box: Vector3 = _aggregate_box["half"]
	if not _is_being_controlled and half_box.x <= SMALL_HULL_HALF and half_box.z <= SMALL_HULL_HALF:
		# Un bloque suelto no cabecea con la ola: le basta una sonda en su centro, sin pendiente, y
		# renovada cada pocos ticks. Con las cuatro de un casco, siete restos hundidos junto a la
		# base costaban 2,3 ms por tick.
		_small_wave_tick -= 1
		if _small_wave_tick < 0:
			_small_wave_tick = SMALL_HULL_WAVE_STRIDE - 1
			_small_wave_h = _water_sampler.get_height_at(xf * probe_center, water_time, planet_pos,
				_wave_filter_length)
			_small_wave_flow = _water_sampler.last_flow
			last_wave_samples = 1
		else:
			last_wave_samples = 0
		plane_center = xf * probe_center
		plane_h = _small_wave_h
		for q in WAVE_PROBES:
			probe_flow[q] = _small_wave_flow
	else:
		# Sin nadie al mando, cada tick renueva solo una diagonal de sondas y la otra repite la
		# lectura anterior (16 ms de retraso): la mitad de consultas de ola por casco.
		var all_probes := _is_being_controlled or _probe_cache_h.size() != WAVE_PROBES
		if all_probes:
			_probe_cache_h.resize(WAVE_PROBES)
			_probe_cache_flow.resize(WAVE_PROBES)
		_probe_phase = 1 - _probe_phase
		last_wave_samples = 0
		for q in WAVE_PROBES:
			var probe_local := probe_center + Vector3(
				quarter.x if (q & 1) != 0 else -quarter.x, 0.0,
				quarter.z if (q & 2) != 0 else -quarter.z)
			probe_pos[q] = xf * probe_local
			if all_probes or int(q == 0 or q == 3) == _probe_phase:
				_probe_cache_h[q] = _water_sampler.get_height_at(probe_pos[q], water_time, planet_pos,
					_wave_filter_length)
				_probe_cache_flow[q] = _water_sampler.last_flow
				last_wave_samples += 1
			probe_h[q] = _probe_cache_h[q]
			probe_flow[q] = _probe_cache_flow[q]
			plane_center += probe_pos[q] / WAVE_PROBES
			plane_h += probe_h[q] / WAVE_PROBES
		slope = _fit_wave_slope(probe_pos, probe_h, plane_center, plane_h, up)
	if profile_sections: _section(&"olas")

	var basis_w := xf.basis
	var origin := xf.origin
	# Cuánto sube la altura sobre el agua por metro recorrido en cada eje del casco. Las cajas de
	# colisión van alineadas con el body, así que vale para todas.
	var surf_grad := up - slope
	var n_x := basis_w.x.dot(surf_grad)
	var n_y := basis_w.y.dot(surf_grad)
	var n_z := basis_w.z.dot(surf_grad)
	var submerged_volume := 0.0
	var buoyant_volume := 0.0
	var weighted_buoyancy_pos := Vector3.ZERO
	# Corriente media que ve el casco, ponderada por volumen desplazado: la parte sumergida es la
	# que el agua empuja, y así la ola que baña solo la proa no arrastra como si bañara el barco entero.
	var weighted_flow := Vector3.ZERO

	for i in vol_arr.size():
		var half: Vector3 = half_arr[i]
		var world_center: Vector3 = xf * pos_arr[i]
		var ux := absf(n_x) * half.x * 2.0
		var uy := absf(n_y) * half.y * 2.0
		var uz := absf(n_z) * half.z * 2.0
		var extent := ux + uy + uz

		var water_r: float = base_water_radius + plane_h + slope.dot(world_center - plane_center)
		var depth: float = water_r - (world_center - planet_pos).length() + extent * 0.5
		if depth <= 0.0:
			continue

		# El empuje de cada caja va en el centroide de su parte mojada, no en la vertical de su
		# centro: al escorar, ese centroide se va hacia la banda que se hunde y da el par adrizante.
		# Con el centro fijo una caja fusionada no adrizaba nada (una balsa de una sola caja, cero), y
		# hacía falta una grúa que sostuviera los barcos a plomo y les impedía volcar nunca.
		var displaced: float = vol_arr[i]
		var buoy_pos := world_center
		if depth < extent:
			var clip := _clip_box(depth, ux, uy, uz)
			displaced *= clip.w
			buoy_pos += basis_w.x * (signf(n_x) * (clip.x - 0.5) * half.x * 2.0) \
				+ basis_w.y * (signf(n_y) * (clip.y - 0.5) * half.y * 2.0) \
				+ basis_w.z * (signf(n_z) * (clip.z - 0.5) * half.z * 2.0)
		if displaced <= 0.0:
			continue

		var local_c: Vector3 = pos_arr[i]
		var q := (1 if local_c.x > probe_center.x else 0) \
			+ (2 if local_c.z > probe_center.z else 0)
		submerged_volume += displaced
		if buoyant_arr[i]:
			buoyant_volume += displaced
			weighted_buoyancy_pos += buoy_pos * displaced
		weighted_flow += probe_flow[q] * displaced

	var water_vel := Vector3.ZERO
	if submerged_volume > 0.0:
		# Todos los empujes son paralelos: una única fuerza en el centro de carena es exactamente
		# equivalente a una por caja, y ahorra N llamadas al servidor de física. Su par va según la
		# normal de la ola y no según up: bajo una ola larga la presión crece en perpendicular a la
		# superficie, y un casco se queda alineado con su pendiente. Con el empuje vertical solo se
		# equilibraba escorando la pendiente × BM/GM (2,5 veces en un casco de 24 m, y sin tope en uno
		# de poca estabilidad). La fuerza neta sigue vertical: el vaivén lateral de la ola ya lo da el
		# arrastre hacia el agua.
		if buoyant_volume > 0.0:
			var buoyancy_center: Vector3 = weighted_buoyancy_pos / buoyant_volume
			var lift := WATER_DENSITY * gravity * buoyant_volume
			var normal := surf_grad.normalized()
			apply_force(normal * lift, buoyancy_center - origin)
			apply_central_force((up - normal) * lift)

		var displaced_mass: float = submerged_volume * WATER_DENSITY
		# El rozamiento se mide contra el agua, no contra el suelo: un casco quieto en un mar que se
		# mueve recibe la misma fuerza que uno navegando en un mar quieto, y acaba arrastrado con la
		# ola. Con linear_drag = 0.3 el casco tarda unos 3 s en igualar la corriente.
		water_vel = weighted_flow / submerged_volume
		last_water_flow = water_vel
		last_displaced_mass = displaced_mass
		var rel_vel: Vector3 = linear_velocity - water_vel
		var drag_velocity := rel_vel
		if movement_type == MovementType.BOAT:
			drag_velocity += forward * rel_vel.dot(forward) * (boat_forward_drag - 1.0)
			apply_central_force(sail_force.limit_length(mass * BoatSailing.MAX_SAIL_ACCELERATION))
			_apply_boat_steering(up, forward, rel_vel, displaced_mass, delta)
			if _is_being_controlled and sailing.row != 0 and sailing.rowers > 0:
				var forward_speed := rel_vel.dot(forward)
				var row_accel := BoatSailing.rowing_acceleration(sailing.row, forward_speed) \
					* BoatSailing.rower_share(sailing.rowers, mass)
				# Un casco de masa mínima no debe pasarse del tope en un solo paso.
				var target := BoatSailing.ROW_SPEED if sailing.row > 0 else -BoatSailing.BACK_SPEED
				var step_limit := absf(target - forward_speed) / maxf(delta, 0.0001)
				apply_central_force(forward * clampf(row_accel, -step_limit, step_limit) * mass)
				sailing.rowing = true
		apply_central_force(-drag_velocity * linear_drag * displaced_mass)
		var radial_vel: float = rel_vel.dot(up)
		apply_central_force(-up * radial_vel * heave_drag * displaced_mass)
		var drag_rotation := angular_velocity
		if movement_type == MovementType.BOAT:
			drag_rotation -= up * angular_velocity.dot(up)
		apply_torque(-drag_rotation * angular_drag * displaced_mass * minf(_drag_length_sq, 10.0))
		_apply_tilt_drag(up, displaced_mass, delta)
	if profile_sections: _section(&"empuje")

	_update_flooding(up, planet_pos, base_water_radius, gravity)
	if profile_sections: _section(&"inundacion")
	_update_wake(submerged_volume, up, planet_pos, base_water_radius, water_vel)
	if profile_sections: _section(&"estela")


## Cota inferior del radio de TODO el casco: su proyección sobre la radial del centro
## de la caja nunca supera la distancia real al planeta. Tiene en cuenta posición local
## de los bloques, escora y escala; mirar solo el origen descartaría barcos grandes.
## La visibilidad no interviene: un casco en el agua sigue flotando fuera de cámara.
func _above_wave_reach(xf: Transform3D, planet_pos: Vector3, max_water_radius: float) -> bool:
	var center: Vector3 = xf * (_aggregate_box["pos"] as Vector3) - planet_pos
	var radius := center.length()
	if radius <= max_water_radius:
		return false
	var radial := center / radius
	var half: Vector3 = _aggregate_box["half"]
	var extent := absf(xf.basis.x.dot(radial)) * half.x \
		+ absf(xf.basis.y.dot(radial)) * half.y \
		+ absf(xf.basis.z.dot(radial)) * half.z
	return radius - extent > max_water_radius


## Sobre tierra firme más alta que la rompiente (según el mapa del mundo), al casco solo puede llegar
## esa rompiente, no el oleaje de mar abierto: con temporal la cota de max_wave_height pasa de 30 m y
## hacía resolver la ola a cada resto varado tierra adentro. El mapa es grueso (unos 100 m por texel)
## y en la costa la altura interpolada queda baja, así que allí no recorta nada.
const INLAND_MARGIN := 4.0

func _inland_above_shore(xf: Transform3D, planet_pos: Vector3, base_water_radius: float) -> bool:
	var world_map: PlanetWorldMap = planet_node.get("world_map")
	if world_map == null or world_map.map == null or not world_map.map.is_valid():
		return false
	var map := world_map.map
	var dir := (xf.origin - planet_pos).normalized()
	var reach := _water_sampler.max_shore_height() + INLAND_MARGIN
	if map.surface_radius_at_dir(dir) - map.sea_level_radius <= reach:
		return false
	return _above_wave_reach(xf, planet_pos, base_water_radius + reach)


## Rumbo controlado y amortiguado aparte del balance: conserva respuesta al maniobrar
## despacio y deja que el oleaje incline el casco. La velocidad máxima de giro queda acotada.
func _apply_boat_steering(up: Vector3, forward: Vector3, relative_velocity: Vector3,
		displaced_mass: float, delta: float) -> void:
	var target := 0.0
	if _is_being_controlled:
		var speed := absf(relative_velocity.dot(forward))
		var authority := lerpf(0.35, 1.0, smoothstep(0.0, 2.0, speed))
		target = clampf(steering_input, -1.0, 1.0) * deg_to_rad(boat_turn_rate_degrees) * authority
	var immersion := clampf(displaced_mass / maxf(mass, MIN_MASS), 0.0, 1.0)
	var blend := 1.0 - exp(-maxf(turn_speed, 0.0) * immersion * delta)
	angular_velocity += up * (target - angular_velocity.dot(up)) * blend


## Un remo por cada aldeano sentado en una bancada con remo (RowingBench colgada de este casco);
## bogan con alguien a bordo y la marcha de remo puesta. Se crean la primera vez.
func _update_oars() -> void:
	var stations: Array[Dictionary] = []
	if movement_type == MovementType.BOAT:
		for child in get_children():
			var bench := child as RowingBench
			if bench == null or not bench.is_rowing():
				continue
			var station := bench.oar_station()
			if not station.is_empty():
				station["key"] = bench.get_instance_id()
				stations.append(station)
	sailing.rowers = stations.size()
	var row := sailing.row if _is_being_controlled and movement_type == MovementType.BOAT and not stations.is_empty() else 0
	if stations.is_empty() and _oars == null:
		return
	if _oars == null:
		_oars = BoatOars.new()
		add_child(_oars)
	_oars.update(row, stations, _hull_version)


## El remo de una bancada en [seat] (marco del body), o {} si queda lejos de la borda (BoatOars.station_at).
func oar_station_at(seat: Vector3, forward := Vector3.FORWARD) -> Dictionary:
	if _recalc_boxes:
		_recalculate_buoyancy_boxes()
	return BoatOars.station_at(seat, _box_pos, _box_half, forward)


## Los remos de este casco (o null si aún no ha tenido remeros).
func oars() -> BoatOars:
	return _oars


func hull_version() -> int:
	return _hull_version


## Echa el ancla bajo el centro del casco y para la marcha. Falso si no es un barco a flote o si
## va demasiado rápido.
func drop_anchor() -> bool:
	if anchored:
		return true
	if not planet_node or movement_type != MovementType.BOAT or last_displaced_mass <= 0.0 \
			or (linear_velocity - last_water_flow).length() > ANCHOR_MAX_SPEED:
		return false
	set_anchor_point(planet_node.global_transform.affine_inverse() * get_hull_center_world())
	sailing.set_gear(0)
	return true


func weigh_anchor() -> void:
	anchored = false


## Fondea en [planet_local] (espacio local del planeta); al cargar la partida.
func set_anchor_point(planet_local: Vector3) -> void:
	_anchor_local = planet_local
	anchored = true


func get_anchor_point() -> Vector3:
	return _anchor_local


## Sujeción del ancla: muelle crítico horizontal hacia el punto de fondeo y freno de guiñada. Por
## aceleración, igual para cualquier casco. Contra corriente, viento u oleaje el casco se aparta
## un poco y vuelve; si algo lo saca más de ANCHOR_DRAG, el ancla garrea tras él.
func _apply_anchor(up: Vector3, delta: float) -> void:
	if not anchored or movement_type != MovementType.BOAT:
		return
	var point: Vector3 = planet_node.global_transform * _anchor_local
	var offset := (get_hull_center_world() - point).slide(up)
	if offset.length() > ANCHOR_DRAG:
		var slack := offset - offset.normalized() * ANCHOR_DRAG
		_anchor_local = planet_node.global_transform.affine_inverse() * (point + slack)
		offset -= slack
	var omega := ANCHOR_STIFFNESS
	var accel := -offset * omega * omega - linear_velocity.slide(up) * 2.0 * omega
	apply_central_force(accel * mass)
	angular_velocity -= up * angular_velocity.dot(up) * (1.0 - exp(-ANCHOR_YAW_DRAG * delta))


## El ancla se crea la primera vez que se echa.
func _update_anchor() -> void:
	if not anchored and _anchor == null:
		return
	if _anchor == null:
		_anchor = BoatAnchor.new()
		add_child(_anchor)
	_anchor.update(anchored, _box_pos, _box_half, _hull_version)


## Pendiente de la superficie del agua (gradiente tangente a up, m/m) por mínimos cuadrados sobre las
## sondas. Regularizado: con el casco de costado las sondas caen casi en vertical, su proyección
## degenera y sin esto la pendiente en esa dirección saldría de dividir entre cero.
static func _fit_wave_slope(pos: PackedVector3Array, h: PackedFloat32Array, center: Vector3,
		mean_h: float, up: Vector3) -> Vector3:
	var e1 := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.UP).normalized()
	var e2 := up.cross(e1)
	var saa := 0.0
	var sab := 0.0
	var sbb := 0.0
	var sah := 0.0
	var sbh := 0.0
	for q in pos.size():
		var d := pos[q] - center
		var a := d.dot(e1)
		var b := d.dot(e2)
		var dh := h[q] - mean_h
		saa += a * a
		sab += a * b
		sbb += b * b
		sah += a * dh
		sbh += b * dh
	var reg := (saa + sbb) * 0.001 + 0.0001
	saa += reg
	sbb += reg
	var det := saa * sbb - sab * sab
	return e1 * ((sah * sbb - sbh * sab) / det) + e2 * ((sbh * saa - sah * sab) / det)


## Parte sumergida exacta de una caja cortada por la superficie del agua, por inclusión-exclusión de
## los símplices que el plano corta desde cada vértice. ux, uy, uz: cuánto sube la altura sobre el
## agua al cruzar la caja de cara a cara por cada eje; depth: lo hundida que está su esquina más honda.
## Devuelve en xyz el centroide de lo mojado en coordenadas de caja 0..1 (0 = la cara más honda de cada
## eje) y en w la fracción de volumen. Un eje casi paralelo a la superficie no corta nada: se integra
## entero (centroide 0.5) en vez de repartir entre casi cero.
static func _clip_box(depth: float, ux: float, uy: float, uz: float) -> Vector4:
	var extent := ux + uy + uz
	var eps := extent * CLIP_EPS
	var ax := ux > eps
	var ay := uy > eps
	var az := uz > eps
	var k := int(ax) + int(ay) + int(az)
	if k == 0:
		return Vector4(0.5, 0.5, 0.5, clampf(depth / maxf(extent, 0.000001), 0.0, 1.0))

	var vol := 0.0
	var mx := 0.0
	var my := 0.0
	var mz := 0.0
	for v in 8:
		var bx := v & 1
		var by := (v >> 1) & 1
		var bz := (v >> 2) & 1
		if (bx == 1 and not ax) or (by == 1 and not ay) or (bz == 1 and not az):
			continue
		var t := depth - bx * ux - by * uy - bz * uz
		if t <= 0.0:
			continue
		var w := t if k == 1 else (t * t if k == 2 else t * t * t)
		if ((bx + by + bz) & 1) == 1:
			w = -w
		vol += w
		# Centroide del símplice de este vértice: a 1/(k+1) de su altura sobre cada eje que corta.
		var r := t / float(k + 1)
		if ax:
			mx += w * (bx + r / ux)
		if ay:
			my += w * (by + r / uy)
		if az:
			mz += w * (bz + r / uz)

	if vol <= 0.0:
		return Vector4(0.5, 0.5, 0.5, 0.0)
	var norm := (1.0 if k == 1 else (2.0 if k == 2 else 6.0)) \
		* (ux if ax else 1.0) * (uy if ay else 1.0) * (uz if az else 1.0)
	return Vector4(mx / vol if ax else 0.5, my / vol if ay else 0.5, mz / vol if az else 0.5,
		clampf(vol / norm, 0.0, 1.0))


## Freno de balance y cabeceo: la parte de la velocidad angular que inclina el casco decae a tasa
## tilt_drag (1/s), sea cual sea su tamaño. angular_drag va por masa desplazada y se topa
## en 10 m², así que en un casco largo casi no toca el cabeceo (en uno de 24 m, ζ ≈ 0.006: cualquier
## golpe de mar lo dejaba oscilando un minuto). La guiñada queda fuera, que es el timón.
func _apply_tilt_drag(up: Vector3, displaced_mass: float, delta: float) -> void:
	var tilt_vel := angular_velocity - up * angular_velocity.dot(up)
	var immersion := minf(displaced_mass / mass, 1.0)
	angular_velocity -= tilt_vel * (1.0 - exp(-tilt_drag * immersion * delta))


## Aplica el peso del agua embarcada como una única fuerza en el centroide cacheado. El estado
## de inundación solo se reevalúa cada FLOOD_RECALC_FRAMES o si el casco ha subido/bajado
## apreciablemente; la fuerza sí se aplica siempre (la física las limpia cada paso).
func _update_flooding(up: Vector3, planet_pos: Vector3, base_water_radius: float, gravity: float) -> void:
	var xf := global_transform
	var radius: float = (xf.origin - planet_pos).length()
	_flood_recalc_countdown -= 1

	if _flood_dirty or _flood_recalc_countdown <= 0 \
			or absf(radius - _flood_last_radius) > FLOOD_RECALC_HEAVE:
		_recalculate_flooding(xf, up, planet_pos, base_water_radius)
		_flood_recalc_countdown = FLOOD_RECALC_FRAMES
		_flood_last_radius = radius
		_flood_dirty = false

	if _flood_volume > 0.0:
		var centroid: Vector3 = xf * _flood_local_centroid
		apply_force(-up * gravity * _flood_volume * WATER_DENSITY, centroid - xf.origin)


## Reevalúa qué compartimentos están inundados y cachea el agua embarcada total y su
## centroide en espacio local del body (el casco se mueve, el centroide relativo no).
func _recalculate_flooding(xf: Transform3D, up: Vector3, planet_pos: Vector3, base_water_radius: float) -> void:
	var acc := Vector4.ZERO

	for comp: Dictionary in _compartments:
		var was_flooded: bool = comp.get("flooded", false)
		var flooded := _is_comp_flooded(comp, planet_pos, base_water_radius)
		comp["flooded"] = flooded
		if flooded != was_flooded:
			_dry_boxes_dirty = true
		if flooded:
			acc += _flood_weight(comp, xf, up, planet_pos, base_water_radius)

	for comp: Dictionary in _breached_comps:
		acc += _flood_weight(comp, xf, up, planet_pos, base_water_radius)

	_flood_volume = acc.w
	if acc.w > 0.0:
		_flood_local_centroid = xf.affine_inverse() * (Vector3(acc.x, acc.y, acc.z) / acc.w)


## Peso del agua de un compartimento (su volumen bajo el nivel del mar) como
## Vector4(centroide de la columna * m³, m³), para acumularlo en una sola fuerza.
func _flood_weight(comp: Dictionary, xf: Transform3D, up: Vector3, planet_pos: Vector3, base_water_radius: float) -> Vector4:
	var aabb: AABB = comp["aabb"]
	var half: Vector3 = aabb.size * 0.5
	var world_center: Vector3 = xf * aabb.get_center()
	var basis_w := xf.basis
	var h_half: float = absf((basis_w.x * half.x).dot(up)) \
		+ absf((basis_w.y * half.y).dot(up)) \
		+ absf((basis_w.z * half.z).dot(up))
	h_half = maxf(h_half, 0.05)

	var bottom_r: float = (world_center - planet_pos).length() - h_half
	var frac: float = clampf((base_water_radius - bottom_r) / (2.0 * h_half), 0.0, 1.0)
	if frac <= 0.0:
		return Vector4.ZERO

	var water: float = (comp["volume"] as float) * frac
	var centroid: Vector3 = world_center + up * h_half * (frac - 1.0)
	return Vector4(centroid.x * water, centroid.y * water, centroid.z * water, water)


## Compartimento del análisis nuevo que comparte celdas con uno previo (muestreo repartido
## por todo el compartimento: un resto vivo en cualquier zona cuenta como "sigue existiendo").
func _find_overlapping_comp(old: Dictionary, comps: Array) -> Dictionary:
	var old_cells: Dictionary = old["cells"]
	var stride: int = maxi(1, old_cells.size() / 64)
	var i := 0
	for cell: Vector3i in old_cells:
		if i % stride == 0:
			for comp: Dictionary in comps:
				if (comp["cells"] as Dictionary).has(cell):
					return comp
		i += 1
	return {}


## true si la apertura más baja del compartimento CON LA ESCORA ACTUAL está bajo el nivel del mar (sin
## ola). Con una sola cota fija, la del análisis a plomo, escorar hacia la otra banda metía la borda en
## el agua sin que la bodega se llenase.
func _is_comp_flooded(comp: Dictionary, planet_pos: Vector3, base_water_radius: float) -> bool:
	if not comp.get("open", false):
		return false
	var openings: PackedVector3Array = comp.get("openings", PackedVector3Array())
	if openings.is_empty():
		return false
	var xf := global_transform
	var up_local := xf.basis.inverse() * (xf.origin - planet_pos).normalized()
	var lowest: Vector3 = openings[0]
	var lowest_h := lowest.dot(up_local)
	for p: Vector3 in openings:
		var h := p.dot(up_local)
		if h < lowest_h:
			lowest_h = h
			lowest = p
	return (xf * lowest - planet_pos).length() <= base_water_radius


## Cajas de compartimentos no inundados (body-local): la máscara del océano. Ordenadas por
## volumen descendente para que un truncado en MAX_INTERIORS pierda solo cajas pequeñas.
## Cacheada: solo se rehace cuando cambian los compartimentos o el conjunto de inundados.
func get_dry_interior_boxes() -> Array:
	if not _dry_boxes_dirty:
		return _dry_boxes_cache
	_dry_boxes_dirty = false

	var out: Array = []
	for comp: Dictionary in _compartments:
		if comp.get("flooded", false):
			continue
		out.append_array(comp["boxes"])
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ha: Vector3 = a["half"]
		var hb: Vector3 = b["half"]
		return ha.x * ha.y * ha.z > hb.x * hb.y * hb.z)
	_dry_boxes_cache = out
	return out


## Estado de inundación para UI/depuración.
func get_flood_state() -> Dictionary:
	var flooded := 0
	for comp: Dictionary in _compartments:
		if comp.get("flooded", false):
			flooded += 1
	return {
		"volume": _flood_volume,
		"capacity": _flood_capacity,
		"compartments": _compartments.size(),
		"flooded": flooded,
		"breached": _breached_comps.size(),
	}


## Emite y caduca los puntos de estela de espuma. Se guardan como offset desde el centro del
## planeta (inmune al rebase del origen flotante); FoamWakeManager los recoge cada frame.
func _update_wake(submerged_volume: float, up: Vector3, planet_pos: Vector3, base_water_radius: float,
		water_vel: Vector3) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	while not _wake_points.is_empty() and now - _wake_points[0]["birth"] > WAKE_LIFETIME:
		_wake_points.pop_front()

	if submerged_volume <= 0.0:
		_wake_active = false
		return
	# Velocidad respecto al agua: un pecio a la deriva viaja con la ola y no abre estela.
	var rel_vel := linear_velocity - water_vel
	var horiz_vel := rel_vel - up * rel_vel.dot(up)
	if horiz_vel.length() < WAKE_MIN_SPEED:
		_wake_active = false
		return

	# La estela nace en la popa, no en el centro: emitida en el centro queda bajo el casco, y un barco
	# largo tarda en despejar su eslora más de lo que vive el punto, así que se apagaba sin asomar.
	# La popa es el extremo de la caja del casco en el sentido contrario a la marcha, no -Z: así vale
	# igual ciando o derivando de costado, y el término vertical solo aporta con el barco escorado.
	var back := -horiz_vel.normalized()
	var stern := get_hull_center_world()
	if _aggregate_box.has("half"):
		var h: Vector3 = _aggregate_box["half"]
		var b := global_transform.basis
		stern += back * (absf(b.x.dot(back)) * h.x
			+ absf(b.y.dot(back)) * h.y
			+ absf(b.z.dot(back)) * h.z)

	# La popa en local: con ella GridManager recoloca la cabeza en cada frame renderizado.
	_wake_stern_local = global_transform.affine_inverse() * stern
	_wake_active = true

	var surf_offset := (stern - planet_pos).normalized() * base_water_radius
	var spacing := maxf(WAKE_SPACING, horiz_vel.length() * WAKE_LIFETIME / float(WAKE_MAX_POINTS))

	# Manga del casco y nada más: el shader une los puntos por tramos, así que el radio no tiene que
	# estirarse para tapar el hueco hasta el siguiente punto.
	var beam := 2.0
	if _aggregate_box.has("half"):
		var h: Vector3 = _aggregate_box["half"]
		beam = clampf(minf(h.x, h.z), 1.5, 12.0)

	# El último punto es la cabeza y va pegada a la popa cada frame; los demás quedan fijos. Emitir
	# solo al cumplir 'spacing' hacía crecer la estela a tirones de 3 m en vez de salir del barco.
	if _wake_points.size() < 2:
		_wake_points.append({"offset": surf_offset, "birth": now, "width": beam})
		_wake_points.append({"offset": surf_offset, "birth": now, "width": beam})
		return

	var head: Dictionary = _wake_points.back()
	head["offset"] = surf_offset
	head["birth"] = now
	head["width"] = beam

	# La cabeza se congela y nace otra en cuanto se aleja lo suficiente del último punto fijo.
	var anchor: Vector3 = _wake_points[_wake_points.size() - 2]["offset"]
	if (surf_offset - anchor).length() >= spacing:
		_wake_points.append({"offset": surf_offset, "birth": now, "width": beam})
		if _wake_points.size() > WAKE_MAX_POINTS:
			_wake_points.pop_front()


func get_wake_points() -> Array:
	return _wake_points


## Popa en el frame renderizado, como offset desde el centro del planeta, o ZERO si el barco no abre
## estela. Los puntos se comprometen a ritmo de física mientras el casco se dibuja con la transform
## interpolada, y a velocidad alta esa diferencia se ve como que la estela se descuelga del barco.
func get_wake_head_offset() -> Vector3:
	if not _wake_active or planet_node == null:
		return Vector3.ZERO
	var stern: Vector3 = get_global_transform_interpolated() * _wake_stern_local
	var base_r: float = planet_node.planet.radius - planet_node.planet.water_radius
	return (stern - planet_node.global_pos).normalized() * base_r


## Centro geométrico del casco en mundo (centro de la bounding box de las cajas de colisión).
func get_hull_center_world() -> Vector3:
	if _recalc_boxes:
		_recalculate_buoyancy_boxes()
	if _aggregate_box.has("pos"):
		return global_transform * (_aggregate_box["pos"] as Vector3)
	return global_position


## Bounding box del casco en espacio local del body: {pos: centro, half: semiejes}.
func get_hull_bounds() -> Dictionary:
	if _recalc_boxes:
		_recalculate_buoyancy_boxes()
	return _aggregate_box


## true si el punto cae dentro de algún compartimento SECO (aire interior sin inundar).
func is_point_in_dry_interior(world_point: Vector3) -> bool:
	if _compartments.is_empty():
		return false
	var local: Vector3 = global_transform.affine_inverse() * world_point
	for comp: Dictionary in _compartments:
		if comp.get("flooded", false):
			continue
		if not (comp["aabb"] as AABB).grow(0.05).has_point(local):
			continue
		for box: Dictionary in comp["boxes"]:
			var d: Vector3 = (local - (box["pos"] as Vector3)).abs()
			var half: Vector3 = box["half"]
			if d.x <= half.x + 0.05 and d.y <= half.y + 0.05 and d.z <= half.z + 0.05:
				return true
	return false


## true si un punto world cae dentro de la bounding box del casco (opcionalmente ampliada).
func contains_point(world_point: Vector3, margin: float = 0.0) -> bool:
	if _recalc_boxes:
		_recalculate_buoyancy_boxes()
	if not _aggregate_box.has("pos"):
		return false
	var xf := global_transform
	if xf != _hull_query_transform:
		_hull_query_transform = xf
		_hull_query_inverse = xf.affine_inverse()
	var local := _hull_query_inverse * world_point
	var d := (local - (_aggregate_box["pos"] as Vector3)).abs()
	var half: Vector3 = _aggregate_box["half"]
	return d.x <= half.x + margin and d.y <= half.y + margin and d.z <= half.z + margin


## Esfera global que envuelve la caja de contains_point (w = radio), o w < 0 sin casco.
func _hull_sphere() -> Vector4:
	if _recalc_boxes:
		_recalculate_buoyancy_boxes()
	if not _aggregate_box.has("pos"):
		return Vector4(0.0, 0.0, 0.0, -1.0)
	var xf := global_transform
	var scale := xf.basis.get_scale()
	var center := xf * (_aggregate_box["pos"] as Vector3)
	var radius := (_aggregate_box["half"] as Vector3).length() * maxf(scale.x, maxf(scale.y, scale.z))
	return Vector4(center.x, center.y, center.z, radius)


func stop() -> void:
	refresh_sails()
	sailing.set_gear(0)
	steering_input = 0.0
