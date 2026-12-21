class_name CropField
extends Node3D

## Un campo de labor: celdas de CELL m de tierra arada sobre una rejilla propia (el marco del nodo:
## Y en la vertical del planeta donde se empezó, X a lo largo de los surcos). Cuelga del planeta
## (PlanetLoader), como lo plantado, y se guarda con la partida. Las celdas que se aran junto a otras
## del campo (a una celda o menos) se le suman, hasta SPAN × SPAN; más allá empieza otro campo.
##
## Cada celda arada puede llevar un cultivo (Crops) que crece mientras está húmeda (la riega el jugador
## con el odre, el labrador o la lluvia: FarmingRules) y en su temporada (el frío de la estación,
## Seasons.chill), a razón de 1/días de Crops.DATA por día de juego. Sin agua o en invierno se para y no
## se pierde nada (salvo con las reglas duras de FarmingRules). Madura se queda madura hasta que se
## cosecha; la celda sigue arada y se puede volver a sembrar.
##
## La tierra la pinta el terreno (Farmland) y las matas son mallas del sotobosque (UnderstoryGeometry,
## Crops.look) en una MultiMesh por malla, con la hierba apartada (farmland_crop). Ver docs/farming.md.
##
## Con [decor] es un campo de los de alrededor de un poblado (SettlementCropland): no está en GROUP (ni se
## ara, ni se siembra, ni se cosecha), no se guarda y no crece con el agua sino con la estación
## (SettlementCropland.stage, cada DECOR_TICK s). Lo pone y lo quita SettlementManager con la cerca.

const Understory = preload("res://scripts/planet/understory_geometry.gd")

const GROUP := &"crop_field"
## Los campos de adorno de los poblados ([decor]): Farmland los pinta, pero nadie los labra.
const DECOR_GROUP := &"crop_field_decor"
## Cada cuánto (s) mira la estación un campo de adorno, y cuántas celdas suyas rellena por fotograma.
const DECOR_TICK := 20.0
const DECOR_FILL := 384
const SCENE := "res://scenes/world/crop_field.tscn"
const CELL := 1.0
const SPAN := Farmland.SPAN
## Hasta dónde de la altura de una celda (m) se le atribuye lo que se mira o se pisa.
const HEIGHT_REACH := 1.5
## Cada cuánto (s) crece, mira la lluvia y sube su tierra a los sombreadores.
const TICK := 2.0
const RAIN_REACH := 200.0
## Lo que se separan las matas del borde de la celda y lo que se descolocan (m).
const PLANT_MARGIN := 0.18
const PLANT_JITTER := 0.06
## A partir de aquí (m) las matas van con la malla del LOD 1.
const NEAR_LOD := 35.0
## Dónde se mide el suelo de cada celda (en celdas desde su esquina): las matas van a la altura que sale
## de ahí, aunque la celda esté en cuesta. Se vuelve a medir con la cámara a menos de SETTLE_REACH m
## (el suelo cargado de cerca): SETTLE_CELLS celdas por TICK, o todas de SETTLE_BATCH en SETTLE_BATCH
## por fotograma al cargar. Lo que se cava o se allana al lado lo siguen así las matas.
const SAMPLES: Array[Vector2] = [Vector2(0.25, 0.25), Vector2(0.75, 0.25), Vector2(0.25, 0.75), Vector2(0.75, 0.75)]
const SETTLE_REACH := 60.0
const SETTLE_CELLS := 24
const SETTLE_BATCH := 96
## Lo que se hunden las matas en la tierra (m), para que el pie no se vea en el aire.
const PLANT_SINK := 0.03
## Lo que tiene que cambiar el tamaño de una mata (escala) para volver a dibujar el campo.
const REDRAW_SCALE := 0.025

## Celdas: Vector2i -> {"y" (altura del suelo en el marco), "h" (la del suelo en los SAMPLES, si ya
## se ha medido), "crop" (&"" sin sembrar), "growth" (0..1), "water" (días de humedad que le quedan),
## "dry" (días seguidos sin agua, para drought_kills)}.
var cells := {}
var entity_id := ""
var save_category := "planet"
var discard_on_load := true

var _tick_left := 0.0
var _visual_dirty := true
var _rng := RandomNumberGenerator.new()
## Malla -> [MultiMeshInstance3D cerca, lejos].
var _multimeshes := {}
## Lo que se dibujó de cada celda sembrada: Vector2i -> [malla, escala].
var _drawn := {}
## Celdas por volver a medir del todo (al cargar) y por dónde va la ronda de medir.
var _settle_pending := 0
var _settle_next := 0
## Para la consola (farm): cuántas veces ha crecido, lo último que pasó y con qué frío.
var _grow_ticks := 0
var _last_days := 0.0
var _last_chill := 0.0
var _core: Object
## El campo de adorno: su plano (de SettlementCropland.plan) y por dónde va rellenando sus celdas.
var decor := false
var decor_block := {}
var _decor_filled := 0
var _decor_total := 0
## Las matas del campo de adorno, calculándose en un hilo (_plant_buffers): la tarea (-1 sin ninguna) y lo que da.
var _decor_task := -1
var _decor_buffers := {}

## El último fotograma en que un campo de adorno hizo algo caro (rellenar celdas o volver a dibujar las
## matas): uno por fotograma, para que un poblado que aparece no se lleve un tirón.
static var _decor_frame := -1

## Los materiales de las matas, compartidos por todos los campos: malla -> [lod0, lod1, material].
static var _looks := {}


func _ready() -> void:
	if decor:
		add_to_group(DECOR_GROUP)
		_decor_total = SettlementCropland.cell_count(decor_block)
		_tick_left = 0.0
		_visual_dirty = false
		return
	add_to_group(GROUP)
	add_to_group(GameManager.SAVEABLE_GROUP)
	if entity_id == "":
		entity_id = "crop_field_%d_%d" % [Time.get_unix_time_from_system(), randi()]
	_rng.randomize()
	_tick_left = randf() * TICK
	_settle_pending = cells.size()
	Farmland.touch()


func _exit_tree() -> void:
	if _decor_task != -1:
		WorkerThreadPool.wait_for_task_completion(_decor_task)
		_decor_task = -1
	Farmland.touch()
	_unregister_materials()


func _process(delta: float) -> void:
	if decor:
		_decor_process(delta)
		return
	_tick_left -= delta
	if _tick_left <= 0.0:
		var span := TICK - _tick_left
		_tick_left = TICK
		_grow(WorldTime.hours_elapsed(span) / 24.0, _precipitation() * WorldTime.hours_elapsed(span))
		if _settle_pending <= 0:
			_settle_round(SETTLE_CELLS)
	if _settle_pending > 0:
		_settle_pending -= _settle_round(SETTLE_BATCH)
	if _visual_dirty:
		_visual_dirty = false
		_rebuild()
	Farmland.update(get_tree(), delta)


## El campo de adorno: rellena sus celdas por tandas, las pone como toca por la estación, sigue el suelo
## de cerca como los demás y vuelve a dibujar las matas (el búfer, en un hilo); lo caro, de un campo en
## cada fotograma.
func _decor_process(delta: float) -> void:
	var frame := Engine.get_process_frames()
	var free := _decor_frame != frame
	if _decor_filled < _decor_total:
		if free:
			_decor_frame = frame
			SettlementCropland.cells_of(decor_block, _decor_filled, DECOR_FILL, cells)
			_decor_filled = mini(_decor_filled + DECOR_FILL, _decor_total)
			if _decor_filled >= _decor_total:
				Farmland.touch()
				_decor_season()
		return
	_tick_left -= delta
	if _tick_left <= 0.0:
		_tick_left = DECOR_TICK
		_decor_season()
		_settle_round(SETTLE_CELLS)
	if _decor_task != -1 and WorkerThreadPool.is_task_completed(_decor_task):
		WorkerThreadPool.wait_for_task_completion(_decor_task)
		_decor_task = -1
		_apply(_decor_buffers)
		_decor_buffers = {}
	if _visual_dirty and free and _decor_task == -1:
		_decor_frame = frame
		_visual_dirty = false
		var items := _snapshot()
		_decor_task = WorkerThreadPool.add_task(func() -> void: _decor_buffers = _plant_buffers(items))
	Farmland.update(get_tree(), delta)


## Siembra, deja crecer o siega cada franja según la estación (SettlementCropland.stage).
func _decor_season() -> void:
	var local := _planet_local()
	var phase := float(decor_block.get("phase", 0.0))
	for key: Vector2i in cells:
		var cell: Dictionary = cells[key]
		var growth := SettlementCropland.stage(cell.plan, phase, local, float(cell.fixed))
		var crop: StringName = cell.plan if growth >= 0.0 else &""
		if crop != cell.crop:
			cell.crop = crop
			_visual_dirty = true
		cell.growth = maxf(growth, 0.0)
		if crop == &"":
			continue
		var look := Crops.look(crop, float(cell.growth))
		var drawn: Array = _drawn.get(key, ["", 0.0])
		if drawn[0] != look[0] or absf(float(drawn[1]) - float(look[1])) > REDRAW_SCALE:
			_visual_dirty = true


# --- Dónde ----------------------------------------------------------------------------------------

## El campo y la celda que hay en [point] (mundo): [CropField, Vector2i], o [] si no es tierra arada.
static func at(tree: SceneTree, point: Vector3) -> Array:
	var best: Array = []
	var best_h := HEIGHT_REACH
	for node in tree.get_nodes_in_group(GROUP):
		var field := node as CropField
		if field == null or field.is_queued_for_deletion():
			continue
		var local := field.global_transform.affine_inverse() * point
		var key := Vector2i(floori(local.x / CELL), floori(local.z / CELL))
		if not field.cells.has(key):
			continue
		var h := absf(local.y - float(field.cells[key].y))
		if h < best_h:
			best = [field, key]
			best_h = h
	return best


## Dónde arar [point] (mundo): [CropField, Vector2i] de un campo al que se suma (su celda está libre,
## toca una suya y cabe en SPAN), o [] si hay que empezar otro. Si ya está arada, [campo, celda, true].
static func for_tilling(tree: SceneTree, point: Vector3) -> Array:
	var here := at(tree, point)
	if not here.is_empty():
		return [here[0], here[1], true]
	for node in tree.get_nodes_in_group(GROUP):
		var field := node as CropField
		if field == null or field.is_queued_for_deletion():
			continue
		var local := field.global_transform.affine_inverse() * point
		if absf(local.y) > HEIGHT_REACH * 2.0:
			continue
		var key := Vector2i(floori(local.x / CELL), floori(local.z / CELL))
		if field.cells.has(key) or not field._touches(key, local.y) or not field._fits(key):
			continue
		return [field, key]
	return []


## Un campo nuevo en [parent] con su primera celda centrada en [point] (mundo), con la vertical [up] y
## los surcos hacia [along] (se proyecta en el plano).
static func create(parent: Node, point: Vector3, up: Vector3, along: Vector3) -> CropField:
	var field := (load(SCENE) as PackedScene).instantiate() as CropField
	var y := up.normalized()
	var x := (along - y * along.dot(y))
	if x.length_squared() < 1e-6:
		x = TerrainLeveling.frame(y).x
	x = x.normalized()
	var basis := Basis(x, y, x.cross(y))
	parent.add_child(field)
	field.global_transform = Transform3D(basis, point - basis.x * CELL * 0.5 - basis.z * CELL * 0.5)
	return field


## La celda de [point] (mundo) en la rejilla de este campo, esté arada o no.
func key_of(point: Vector3) -> Vector2i:
	var local := global_transform.affine_inverse() * point
	return Vector2i(floori(local.x / CELL), floori(local.z / CELL))


## El centro de la celda [key] en el suelo (mundo); sin arar, a la altura de la rejilla.
func cell_center(key: Vector2i) -> Vector3:
	var y := float(cells[key].y) if cells.has(key) else 0.0
	return global_transform * Vector3((key.x + 0.5) * CELL, y, (key.y + 0.5) * CELL)


## La vertical del campo (mundo).
func up() -> Vector3:
	return global_transform.basis.y.normalized()


## Las celdas que ocupa: posición (la mínima) y tamaño, en celdas.
func bounds() -> Rect2i:
	if cells.is_empty():
		return Rect2i()
	var low := Vector2i(1 << 20, 1 << 20)
	var high := -low
	for key: Vector2i in cells:
		low = low.min(key)
		high = high.max(key)
	return Rect2i(low, high - low + Vector2i.ONE)


func _fits(key: Vector2i) -> bool:
	if cells.is_empty():
		return true
	var box := bounds().expand(key)
	return box.size.x <= SPAN and box.size.y <= SPAN


## Si [key] toca (a una celda o menos) una celda arada que está a una altura parecida a [y].
func _touches(key: Vector2i, y: float) -> bool:
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var other: Variant = cells.get(key + Vector2i(dx, dz))
			if other != null and absf(float(other.y) - y) <= HEIGHT_REACH:
				return true
	return false


# --- Labrar ---------------------------------------------------------------------------------------

## Ara [key] con el suelo a la altura [y] (en el marco). false si no cabe en el campo.
func till(key: Vector2i, y: float) -> bool:
	if cells.has(key):
		cells[key].y = y
		return true
	if not _fits(key):
		return false
	cells[key] = {"y": y, "crop": &"", "growth": 0.0, "water": 0.0, "dry": 0.0}
	Farmland.touch()
	_visual_dirty = true
	return true


## Siembra [crop] en [key] (arada y vacía). false si no se puede.
func sow(key: Vector2i, crop: StringName) -> bool:
	var cell: Variant = cells.get(key)
	if cell == null or cell.crop != &"" or not Crops.has(crop):
		return false
	cell.crop = crop
	cell.growth = 0.0
	cell.dry = 0.0
	_visual_dirty = true
	return true


## Riega [key] (arada) hasta FarmingRules.water_days. false si no le hacía falta.
func water(key: Vector2i) -> bool:
	var cell: Variant = cells.get(key)
	var full := FarmingRules.current().water_days
	if cell == null or float(cell.water) >= full * 0.75:
		return false
	cell.water = full
	cell.dry = 0.0
	Farmland.touch()
	return true


## Si [key] está sembrada y madura.
func ripe(key: Vector2i) -> bool:
	var cell: Variant = cells.get(key)
	return cell != null and cell.crop != &"" and float(cell.growth) >= 1.0


## Si [key] está sembrada, sin madurar y seca (le hace falta agua para seguir).
func thirsty(key: Vector2i) -> bool:
	var cell: Variant = cells.get(key)
	return cell != null and cell.crop != &"" and float(cell.growth) < 1.0 \
		and float(cell.water) < FarmingRules.current().water_days * 0.25


## Si [key] está arada y sin sembrar.
func empty(key: Vector2i) -> bool:
	var cell: Variant = cells.get(key)
	return cell != null and cell.crop == &""


## Cosecha [key] si está madura: lo que da ([[id, cantidad]]); la celda queda arada y vacía.
func harvest(key: Vector2i) -> Array:
	if not ripe(key):
		return []
	var cell: Dictionary = cells[key]
	var out := Crops.roll_yield(cell.crop, _rng)
	cell.crop = &""
	cell.growth = 0.0
	_visual_dirty = true
	return out


## Lo húmeda que está [key] (0..1), para el dibujo de la tierra.
func wetness(key: Vector2i) -> float:
	var cell: Variant = cells.get(key)
	if cell == null:
		return 0.0
	return clampf(float(cell.water) / maxf(FarmingRules.current().water_days * 0.5, 0.01), 0.0, 1.0)


## El cultivo de [key] y lo crecido, para los avisos: [crop, growth].
func state(key: Vector2i) -> Array:
	var cell: Variant = cells.get(key)
	return [cell.crop, float(cell.growth)] if cell != null else [&"", 0.0]


# --- Crecer ---------------------------------------------------------------------------------------

## Pasan [days] días de juego con [rain] horas de lluvia plena encima.
func _grow(days: float, rain: float) -> void:
	if days <= 0.0 or cells.is_empty():
		return
	var rules := FarmingRules.current()
	var chill := Seasons.chill(_planet_local())
	_grow_ticks += 1
	_last_days = days
	_last_chill = chill
	var wet_before := _wet_signature()
	for key: Vector2i in cells:
		var cell: Dictionary = cells[key]
		if rain > 0.0 and float(cell.water) < rules.rain_cap_days:
			cell.water = minf(float(cell.water) + rain * rules.rain_days_per_hour, rules.rain_cap_days)
		var had_water := float(cell.water) > 0.0
		cell.water = maxf(float(cell.water) - days, 0.0)
		var crop: StringName = cell.crop
		if crop == &"" or float(cell.growth) >= 1.0:
			continue
		if rules.frost_spoils and Crops.frozen(crop, chill):
			_spoil(cell)
			continue
		if not had_water:
			cell.dry = float(cell.dry) + days
			if rules.drought_kills and float(cell.dry) >= rules.drought_days:
				_spoil(cell)
			continue
		cell.dry = 0.0
		var rate := Crops.season_factor(crop, chill) * rules.growth_speed / maxf(float(Crops.of(crop).days), 0.01)
		var grown := float(cell.growth) + days * rate
		cell.growth = 1.0 if grown > 0.999 else grown
		var look := Crops.look(crop, float(cell.growth))
		var drawn: Array = _drawn.get(key, ["", 0.0])
		if drawn[0] != look[0] or absf(float(drawn[1]) - float(look[1])) > REDRAW_SCALE:
			_visual_dirty = true
	if _wet_signature() != wet_before:
		Farmland.touch()


func _spoil(cell: Dictionary) -> void:
	cell.crop = &""
	cell.growth = 0.0
	cell.dry = 0.0
	_visual_dirty = true


## Cuántas celdas se ven húmedas, a grandes rasgos: para no subir la tierra sin que cambie.
func _wet_signature() -> int:
	var total := 0
	for key: Vector2i in cells:
		total += roundi(wetness(key) * 4.0)
	return total


## Cuánto llueve (0-1) encima, si está cerca del jugador; la nieve cuenta la mitad.
func _precipitation() -> float:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or camera.global_position.distance_to(global_position) > RAIN_REACH:
		return 0.0
	var weather := get_tree().get_first_node_in_group("weather") as WeatherController
	if weather == null:
		return 0.0
	var local := weather.get_local_precipitation()
	return clampf(local.x + local.y * 0.5, 0.0, 1.0)


## Su sitio respecto al centro del planeta (para Seasons).
func _planet_local() -> Vector3:
	var terrain := get_parent().get("voxel_terrain") as Node3D if get_parent() != null else null
	var center := terrain.global_position if terrain != null else Vector3.ZERO
	return global_position - center


# --- El suelo ------------------------------------------------------------------------------------

## Mide el suelo de [key] en sus SAMPLES con [tool] (el de TerrainLeveling.voxel_tool, el del allanado,
## que afina el rayo). 1 si ha cambiado, 0 si no, -1 si no hay suelo cargado.
func settle(key: Vector2i, tool: VoxelTool) -> int:
	var cell: Variant = cells.get(key)
	if cell == null or tool == null:
		return -1
	var xf := global_transform
	var to_local := xf.affine_inverse()
	var up := up()
	var old: Array = cell.get("h", [])
	var heights: Array = []
	var found := 0
	for k in SAMPLES.size():
		var at := xf * Vector3((key.x + SAMPLES[k].x) * CELL, _height_at(cell, SAMPLES[k].x, SAMPLES[k].y),
			(key.y + SAMPLES[k].y) * CELL)
		var h := TerrainLeveling.ground_height(tool, at, up)
		if is_nan(h):
			heights.append(float(old[k]) if old.size() == SAMPLES.size() else float(cell.y))
		else:
			heights.append((to_local * (at + up * h)).y)
			found += 1
	if found == 0:
		return -1
	var changed := old.size() != heights.size()
	var sum := 0.0
	for k in heights.size():
		sum += float(heights[k])
		if not changed and absf(float(heights[k]) - float(old[k])) > 0.01:
			changed = true
	cell.h = heights
	cell.y = sum / heights.size()
	if changed:
		_visual_dirty = true
	return 1 if changed else 0


## Vuelve a medir [key] y las celdas a dos o menos (lo que toca un golpe de azada al allanar).
func settle_around(key: Vector2i, tool: VoxelTool) -> void:
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			var other := key + Vector2i(dx, dz)
			if cells.has(other):
				settle(other, tool)


## La altura del suelo en el punto ([fx], [fz]) de la celda (0..1 desde su esquina): entre los cuatro
## SAMPLES medidos, o la de la celda si aún no se han medido.
static func _height_at(cell: Dictionary, fx: float, fz: float) -> float:
	var h: Array = cell.get("h", [])
	if h.size() != 4:
		return float(cell.y)
	var u := (fx - 0.25) / 0.5
	var v := (fz - 0.25) / 0.5
	var near := lerpf(float(h[0]), float(h[1]), u)
	var far := lerpf(float(h[2]), float(h[3]), u)
	return lerpf(near, far, v)


## Mide hasta [count] celdas más de la ronda si la cámara está cerca y hay suelo: cuántas ha medido.
func _settle_round(count: int) -> int:
	if cells.is_empty():
		return 0
	var camera := get_viewport().get_camera_3d()
	var box := bounds()
	var middle := global_transform * Vector3((box.position.x + box.size.x * 0.5) * CELL, 0.0,
		(box.position.y + box.size.y * 0.5) * CELL)
	if camera == null or camera.global_position.distance_to(middle) > SETTLE_REACH + box.size.length() * 0.5 * CELL:
		return 0
	var terrain := get_parent().get("voxel_terrain") as VoxelLodTerrain if get_parent() != null else null
	if terrain == null:
		return 0
	var tool := TerrainLeveling.voxel_tool(terrain)
	var keys := cells.keys()
	var done := 0
	for i in mini(count, keys.size()):
		_settle_next = (_settle_next + 1) % keys.size()
		if settle(keys[_settle_next], tool) >= 0:
			done += 1
	return done


# --- Lo que se ve ---------------------------------------------------------------------------------

## Vuelve a poner las matas: por malla, el búfer de la MultiMesh entero de una vez (12 floats por mata, las
## filas de su transformada), con el azar de cada celda sembrado por ella (no se mueven al volver a dibujar).
## Un campo de adorno lo calcula en un hilo (_decor_process).
func _rebuild() -> void:
	_apply(_plant_buffers(_snapshot()))


## Lo que hace falta de cada celda sembrada para poner sus matas, sin tocar luego cells (va a un hilo):
## [[celda, cultivo, malla, escala, alturas de sus SAMPLES ([] sin medir), altura]]. Anota lo dibujado.
func _snapshot() -> Array:
	var items: Array = []
	_drawn.clear()
	for key: Vector2i in cells:
		var cell: Dictionary = cells[key]
		if cell.crop == &"":
			continue
		var look := Crops.look(cell.crop, float(cell.growth))
		if String(look[0]) == "":
			continue
		_drawn[key] = look
		items.append([key, cell.crop, look[0], float(look[1]), cell.get("h", []), float(cell.y)])
	return items


## Los búferes de las matas de [items] (de _snapshot): malla -> PackedFloat32Array. Sin estado: va en un hilo.
static func _plant_buffers(items: Array) -> Dictionary:
	# Primero cuántas matas lleva cada malla; luego cada búfer, ya de su tamaño.
	var counts := {}
	for item: Array in items:
		var plants: Vector2i = Crops.of(item[1]).plants
		counts[item[2]] = int(counts.get(item[2], 0)) + plants.x * plants.y
	var by_look := {}
	for mesh_name: String in counts:
		var buffer := PackedFloat32Array()
		buffer.resize(int(counts[mesh_name]) * 12)
		by_look[mesh_name] = buffer
	var rng := RandomNumberGenerator.new()
	var inner := CELL - PLANT_MARGIN * 2.0
	for mesh_name: String in counts:
		# Un búfer cada vez, solo en esta variable: compartido, cada escritura lo copiaría entero.
		var buffer: PackedFloat32Array = by_look[mesh_name]
		by_look.erase(mesh_name)
		var i := 0
		for item: Array in items:
			if item[2] != mesh_name:
				continue
			var key: Vector2i = item[0]
			var plants: Vector2i = Crops.of(item[1]).plants
			var size: float = item[3]
			rng.seed = hash([key, item[1]])
			var h: Array = item[4]
			var measured := h.size() == 4
			var flat: float = item[5]
			for row in plants.y:
				# Los surcos a 1/4 y 3/4 de la celda (los caballones que pinta el terreno).
				var z := (key.y + (row + 0.5) / plants.y) * CELL
				for k in plants.x:
					var x := key.x * CELL + PLANT_MARGIN + inner * (k + 0.5) / plants.x
					x += rng.randf_range(-PLANT_JITTER, PLANT_JITTER)
					var pz := z + rng.randf_range(-PLANT_JITTER, PLANT_JITTER)
					var y := flat
					if measured:
						# _height_at, sin pasar por el diccionario en cada mata.
						var u := (x / CELL - key.x - 0.25) / 0.5
						var v := (pz / CELL - key.y - 0.25) / 0.5
						y = lerpf(lerpf(float(h[0]), float(h[1]), u), lerpf(float(h[2]), float(h[3]), u), v)
					var scale := size * rng.randf_range(0.85, 1.1)
					var turn := rng.randf() * TAU
					var c := cos(turn) * scale
					var s := sin(turn) * scale
					# Basis(UP, turn) · scale por filas: (c, 0, s | x), (0, scale, 0 | y), (-s, 0, c | z).
					buffer[i] = c
					buffer[i + 2] = s
					buffer[i + 3] = x
					buffer[i + 5] = scale
					buffer[i + 7] = y - PLANT_SINK
					buffer[i + 8] = -s
					buffer[i + 10] = c
					buffer[i + 11] = pz
					i += 12
		by_look[mesh_name] = buffer
	return by_look


## Pone en las MultiMesh los búferes de [by_look] (de _plant_buffers) y vacía las de las mallas que ya no hay.
func _apply(by_look: Dictionary) -> void:
	for mesh_name: String in _multimeshes.keys():
		if not by_look.has(mesh_name):
			for instance: MultiMeshInstance3D in _multimeshes[mesh_name]:
				instance.multimesh.instance_count = 0
	for mesh_name: String in by_look:
		var pair: Array = _multimeshes.get(mesh_name, [])
		if pair.is_empty():
			pair = _make_instances(mesh_name)
			_multimeshes[mesh_name] = pair
		var buffer: PackedFloat32Array = by_look[mesh_name]
		for instance: MultiMeshInstance3D in pair:
			var mm := instance.multimesh
			if mm.instance_count != buffer.size() / 12:
				mm.instance_count = buffer.size() / 12
			mm.buffer = buffer


func _make_instances(mesh_name: String) -> Array:
	var look := _look(mesh_name)
	var out: Array = []
	for lod in 2:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = look[lod]
		var instance := MultiMeshInstance3D.new()
		instance.name = "%s_%d" % [mesh_name, lod]
		# Las matas se recolocan cuando crecen, fuera del paso de física: con la interpolación del
		# proyecto (physics/common/physics_interpolation) el motor no siempre las movía.
		instance.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		instance.multimesh = mm
		instance.material_override = look[2]
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if lod == 0:
			instance.visibility_range_end = NEAR_LOD
		else:
			instance.visibility_range_begin = NEAR_LOD
			instance.visibility_range_end = 180.0
		add_child(instance)
		out.append(instance)
	_register_material(look[2])
	return out


## Hace de una vez las mallas de todos los cultivos (la primera de cada una cuesta de 1 a 17 ms): al cargar,
## para que no se lleve el tirón el primer campo que se vea.
static func warm_looks() -> void:
	_look(Crops.SPROUT)
	for crop: StringName in Crops.LIST:
		_look(Crops.of(crop).young)
		_look(Crops.of(crop).ripe)


## Las mallas (LOD 0 y 1) y el material de [mesh_name], compartidos.
static func _look(mesh_name: String) -> Array:
	if _looks.has(mesh_name):
		return _looks[mesh_name]
	var lods: Array = Understory.build(mesh_name)
	var material := (lods[0] as ArrayMesh).surface_get_material(0).duplicate() as ShaderMaterial
	material.set_shader_parameter("farmland_crop", true)
	var out := [lods[0], lods[1], material]
	_looks[mesh_name] = out
	return out


func _register_material(material: Material) -> void:
	var core := _planet_core()
	if core != null and core.has_method("register_planet_material"):
		core.register_planet_material(material)


func _unregister_materials() -> void:
	var core := _planet_core()
	if core == null or not core.has_method("unregister_planet_material"):
		return
	# Los materiales se comparten: solo se dan de baja si no queda otro campo que los use.
	for group in [GROUP, DECOR_GROUP]:
		for node in get_tree().get_nodes_in_group(group):
			if node != self:
				return
	for mesh_name: String in _looks:
		core.unregister_planet_material(_looks[mesh_name][2])


func _planet_core() -> Object:
	if _core == null and get_parent() != null:
		_core = get_parent().get("planet") as Object
	return _core


# --- Consola -------------------------------------------------------------------------------------

## Cómo va el campo, para la consola (farm): por cultivo, cuántas celdas, lo crecido (menos-más) y el
## agua más baja; el frío, lo que le deja crecer y los pasos de crecer que lleva.
func debug_text() -> String:
	var by_crop := {}
	for key: Vector2i in cells:
		var cell: Dictionary = cells[key]
		if cell.crop == &"":
			continue
		var entry: Array = by_crop.get(cell.crop, [0, 2.0, -1.0, INF, 0])
		entry[0] += 1
		entry[1] = minf(entry[1], float(cell.growth))
		entry[2] = maxf(entry[2], float(cell.growth))
		entry[3] = minf(entry[3], float(cell.water))
		entry[4] += 1 if _drawn.has(key) else 0
		by_crop[cell.crop] = entry
	var lines: PackedStringArray = [tr("CON_FARM_FIELD") % [cells.size(), _grow_ticks, _last_days, _last_chill]]
	for crop: StringName in by_crop:
		var e: Array = by_crop[crop]
		lines.append("  " + tr("CON_FARM_CROP") % [tr(String(Crops.of(crop).name)), e[0], e[4], roundi(e[1] * 100.0),
			roundi(e[2] * 100.0), e[3], Crops.season_factor(crop, _last_chill)])
	return "\n".join(lines)


# --- Guardado -------------------------------------------------------------------------------------

func get_save_data() -> Dictionary:
	var t := transform
	var list: Array = []
	for key: Vector2i in cells:
		var cell: Dictionary = cells[key]
		var entry := [key.x, key.y, snappedf(float(cell.y), 0.001), String(cell.crop),
			snappedf(float(cell.growth), 0.0001), snappedf(float(cell.water), 0.001), snappedf(float(cell.dry), 0.001)]
		for h in cell.get("h", []):
			entry.append(snappedf(float(h), 0.001))
		list.append(entry)
	return {"basis": [t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y,
		t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z], "origin": [t.origin.x, t.origin.y, t.origin.z],
		"cells": list}


func restore_save_data(data: Dictionary) -> void:
	var b: Array = data.get("basis", [])
	var p: Array = data.get("origin", [])
	if b.size() == 9 and p.size() == 3:
		transform = Transform3D(Basis(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]),
			Vector3(b[6], b[7], b[8])), Vector3(p[0], p[1], p[2]))
	cells.clear()
	for raw in data.get("cells", []):
		if not raw is Array or (raw as Array).size() < 7:
			continue
		var entry: Array = raw
		var crop := StringName(entry[3])
		var cell := {"y": float(entry[2]),
			"crop": crop if Crops.has(crop) else &"", "growth": clampf(float(entry[4]), 0.0, 1.0),
			"water": float(entry[5]), "dry": float(entry[6])}
		if entry.size() >= 7 + SAMPLES.size():
			cell.h = entry.slice(7, 7 + SAMPLES.size())
		cells[Vector2i(int(entry[0]), int(entry[1]))] = cell
	_settle_pending = cells.size()
	_visual_dirty = true
	Farmland.touch()
