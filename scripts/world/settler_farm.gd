class_name SettlerFarm extends SettlerTask

## El colono labrador: lleva un campo (CropField) en su zona del trono y siembra en él su cultivo (el
## turno del oficio, SettlerWork.shift: el índice en Crops.LIST). Cada vez que acaba algo mira qué toca,
## por este orden:
## 1. cosechar lo maduro de su zona (de cualquier cultivo) y, con el morral cargado (UNLOAD) o sin nada
##    más que hacer, llevarlo al cofre: al comedero lo que se come si no hay cocinero (food_drop) y si
##    no, al cofre que acepte labrar (Storage.jobs); de su semilla se queda SEED_STOCK;
## 2. regar lo sembrado que está seco, con el agua de los odres de su morral, que llena en el bebedero
##    de la base que tenga agua (sin odre o sin agua, solo la lluvia);
## 3. sembrar lo arado vacío con la semilla de su cultivo, de su morral o, si no lleva, de los cofres de
##    la base;
## 4. arar lo que falta de su zona (las celdas que caen en su rectángulo, WorkArea, como mucho MAX_CELLS,
##    de un campo que empieza en el centro con los surcos a lo largo de la zona, o del que ya haya allí)
##    con la azada de su morral.
## Sin nada que hacer, hace su vida y vuelve a mirar (SettlerWork.rest_done). Nunca dos en la misma
## celda (_claims).
##
## Lejos del jugador no ara (sin terreno no hay suelo): una vez cada AWAY_EVERY s cosecha lo maduro de
## su zona y lo guarda, siembra lo vacío y riega lo seco con el agua de los bebederos, sin moverse, hasta
## AWAY_CELLS celdas. Ver docs/farming.md y docs/villagers.md.

enum Phase {SEEK, TILL, SOW, WATER, HARVEST, SEED, FILL, UNLOAD}

## A qué distancia en el plano del centro de una celda trabaja en ella (m).
const CELL_REACH := 0.9
const CHEST_REACH := 1.8
const TROUGH_REACH := 1.6
## Agachado sembrando, regando o cosechando (s, a su ritmo).
const ACT_TIME := 1.4
const HOE_SPEED := 1.0
const HOE_PAUSE := Vector2(0.3, 0.7)
## Celdas como mucho por zona (un campo entero, CropField.SPAN de lado) y, en una zona redonda (las de
## partidas viejas), su radio como mucho (m). El plan de la zona se rehace cada PLAN_EVERY s (o al
## cambiar de campo): con un campo grande son miles de celdas.
const MAX_CELLS := CropField.SPAN * CropField.SPAN
const MAX_RADIUS := CropField.SPAN * 0.5
const PLAN_EVERY := 10.0
## Lo que lleva cosechado antes de ir al cofre; la semilla que se guarda en el morral.
const UNLOAD := 16
const SEED_STOCK := 12
const THINK_EVERY := 1.0
const AWAY_EVERY := 40.0
const AWAY_CELLS := 6

## Lo que tiene cada uno: "campo:x:z" -> Companion.
static var _claims := {}

var _phase := Phase.SEEK
var _field: CropField
var _cell := Vector2i.ZERO
var _act_left := 0.0
var _swing_left := 0.0
var _impact_at := -1.0
var _pause_left := 0.0
var _think_left := 0.0
var _away_left := 0.0
## Los tragos que lleva en los odres.
var _water := 0
## Las celdas que no se pueden arar (algo encima, roca): no se vuelven a intentar.
var _skip := {}
## El último plan (_plan), de qué campo, y hasta cuándo vale.
var _plan_cache: Array = []
var _plan_field := -1
var _plan_until := -INF
var _chest: Storage
var _trough: WaterTrough


func crop() -> StringName:
	return Crops.at(w.shift) if Crops.at(w.shift) != &"" else Crops.BARLEY


func stop() -> void:
	_release()


func paused() -> void:
	_release()
	_swing_left = 0.0
	_impact_at = -1.0
	_act_left = 0.0


func describe() -> String:
	var what := c.tr(SettlerOrders.name_of(SettlerWork.Job.FARM, w.shift))
	match w.status:
		SettlerWork.Status.OFF_HOURS:
			return c.tr("SETTLER_OFF_HOURS") % [what, w.gathered]
		SettlerWork.Status.AWAY:
			return c.tr("SETTLER_AWAY") % [what, w.gathered]
	return c.tr("SETTLER_WORKING") % [what, w.gathered]


func save_data() -> Dictionary:
	return {"water": _water} if _water > 0 else {}


func restore(data: Dictionary) -> void:
	_water = int(data.get("water", 0))


# --- Cerca ----------------------------------------------------------------------------------------

func step(delta: float) -> Array:
	if _swing_left > 0.0:
		_swing_left -= delta
		if _impact_at >= 0.0:
			_impact_at -= delta
			if _impact_at < 0.0:
				_till_impact()
		return still()
	w.status = SettlerWork.Status.WORKING
	match _phase:
		Phase.TILL:
			return _at_cell(delta)
		Phase.SOW, Phase.WATER, Phase.HARVEST:
			_free_hands()
			return _at_cell(delta)
		Phase.SEED, Phase.UNLOAD:
			_free_hands()
			return _at_chest(delta)
		Phase.FILL:
			_free_hands()
			return _at_trough(delta)
	_think_left -= delta
	if _think_left > 0.0:
		return still()
	_think_left = THINK_EVERY
	_choose()
	return still()


## Qué toca ahora (ver arriba).
func _choose() -> void:
	_release()
	if _field == null or not is_instance_valid(_field):
		_field = _find_field()
	var plan := _plan()
	# 1. Cosechar; con el morral cargado, al cofre.
	if _produce() >= UNLOAD and _unload_chest() != null:
		_go_chest(Phase.UNLOAD, _unload_chest())
		return
	if _pick(plan, func(key: Vector2i) -> bool: return _field.ripe(key), Phase.HARVEST):
		return
	# 2. Regar lo seco.
	var dry := _field != null and plan.any(func(key: Vector2i) -> bool: return _field.thirsty(key) and not _taken(key))
	if dry and _water > 0 and _pick(plan, func(key: Vector2i) -> bool: return _field.thirsty(key), Phase.WATER):
		return
	if dry and _water <= 0 and capacity() > 0:
		_trough = _trough_with_water()
		if _trough != null:
			_phase = Phase.FILL
			return
	# 3. Sembrar lo vacío.
	var seed := ItemCatalog.get_item(Crops.seed_of(crop()))
	var empty := _field != null and plan.any(func(key: Vector2i) -> bool: return _field.empty(key) and not _taken(key))
	if empty and carried(seed) > 0 and _pick(plan, func(key: Vector2i) -> bool: return _field.empty(key), Phase.SOW):
		return
	if empty and carried(seed) <= 0:
		var source := _seed_chest(seed)
		if source != null:
			_go_chest(Phase.SEED, source)
			return
	# 4. Arar lo que falta.
	var untilled := plan.filter(func(key: Vector2i) -> bool:
		return (_field == null or not _field.cells.has(key)) and not _skip.has(key) and not _taken(key))
	if not untilled.is_empty():
		if _hoe() == null:
			w.block("SETTLER_NEED_HOE")
			return
		_cell = untilled[0]
		_claim(_cell)
		_phase = Phase.TILL
		return
	# Nada más: lo cosechado, al cofre; y si falta semilla, lo dice.
	if _produce() > 0 and _unload_chest() != null:
		_go_chest(Phase.UNLOAD, _unload_chest())
		return
	if empty and carried(seed) <= 0:
		w.block("SETTLER_NO_SEED", [seed.get_display_name().to_lower() if seed != null else ""])
		return
	w.rest_done()


## Elige la celda de [plan] más cercana a él que cumpla [test] y nadie tenga; true si la hay.
func _pick(plan: Array, test: Callable, phase: Phase) -> bool:
	if _field == null:
		return false
	var best := Vector2i.ZERO
	var best_d := INF
	for key: Vector2i in plan:
		if not _field.cells.has(key) or _taken(key) or not bool(test.call(key)):
			continue
		var d := _field.cell_center(key).distance_squared_to(c.global_position)
		if d < best_d:
			best = key
			best_d = d
	if not is_finite(best_d):
		return false
	_cell = best
	_claim(best)
	_phase = phase
	return true


## Ir a la celda y hacer en ella lo de la fase.
func _at_cell(delta: float) -> Array:
	var target := _cell_world()
	if not target.is_finite():
		_phase = Phase.SEEK
		return still()
	var state := walk(target, CELL_REACH, delta, self)
	if state == Walk.GOING:
		return [heading, SettlerWork.WALK_SPEED]
	if state == Walk.GAVE_UP:
		_skip[_cell] = true
		_phase = Phase.SEEK
		_release()
		return still()
	c._face(target - c.global_position, delta)
	if _phase == Phase.TILL:
		return _hoeing(target, delta)
	if _act_left <= 0.0:
		_act_left = ACT_TIME / w.pace()
		c.play_work(AnimSplice.BUTCHER if c.has_anim(AnimSplice.BUTCHER) else Villager.ANIM_DIG, 1.0)
		c.set_busy(_act_left)
	_act_left -= delta
	if _act_left > 0.0:
		return still()
	_act_left = 0.0
	match _phase:
		Phase.SOW:
			_sow_cell()
		Phase.WATER:
			if _field.water(_cell):
				_water -= 1
		Phase.HARVEST:
			_harvest_cell()
	_phase = Phase.SEEK
	_release()
	_think_left = 0.0
	return still()


func _hoeing(target: Vector3, delta: float) -> Array:
	var hoe := _hoe()
	if hoe == null:
		_phase = Phase.SEEK
		return still()
	_pause_left -= delta
	var toward := c._tangent(target - c.global_position)
	if _pause_left > 0.0 or (toward != Vector3.ZERO and c.facing().angle_to(toward) > deg_to_rad(30.0)):
		return still()
	c.hold_work_tool(hoe)
	var move: Dictionary = MeleeMoveset.VERTICAL
	c.play_work(move.anim, HOE_SPEED)
	var hit: Vector2 = move.hit
	_impact_at = (hit.x + hit.y) * 0.5 / HOE_SPEED
	_swing_left = float(move.end) / HOE_SPEED
	c.set_busy(_swing_left)
	_pause_left = c._rng.randf_range(HOE_PAUSE.x, HOE_PAUSE.y) / w.pace()
	return still()


## El azadazo llega: ara la celda (o la deja si no se puede).
func _till_impact() -> void:
	var terrain := c._terrain as VoxelLodTerrain
	var hoe := _hoe()
	if terrain == null or hoe == null:
		_phase = Phase.SEEK
		return
	var center := _cell_world()
	var up := _up_at(center)
	if PlayerFarming.blocked_at(c.get_world_3d().direct_space_state, center, up, [c.get_rid()]) \
			or _rocky(center, up):
		_skip[_cell] = true
		_phase = Phase.SEEK
		_release()
		return
	if not TerrainLeveling.apply(terrain, center, up, PlayerFarming.TILL_LEVEL * maxf(hoe.harvest_multiplier, 1.0)):
		_phase = Phase.SEEK
		_release()
		return
	if _field == null or not is_instance_valid(_field):
		_field = CropField.create(terrain.get_parent(), center, up, _along(up))
		_cell = Vector2i.ZERO
	PlayerFarming.till_cell(_field, _cell, terrain)
	DigDust.burst(c, center + up * 0.05, up, up, DigDust.color_of(&"dirt"), 0.4)
	_phase = Phase.SEEK
	_release()
	_think_left = 0.0


func _sow_cell() -> void:
	var seed := ItemCatalog.get_item(Crops.seed_of(crop()))
	if seed == null or carried(seed) <= 0 or not _field.empty(_cell):
		return
	if _field.sow(_cell, crop()):
		c.pack.remove_item(seed, 1)
		var up := _field.up()
		DigDust.burst(c, _field.cell_center(_cell) + up * 0.05, up, up, DigDust.color_of(&"dirt"), 0.2)


func _harvest_cell() -> void:
	for entry: Array in _field.harvest(_cell):
		var data := ItemCatalog.get_item(entry[0])
		if data == null:
			continue
		var left := c.pack.add_item(data, int(entry[1]))
		w.gathered += int(entry[1]) - left
		if left > 0:
			_store_direct(data, left)


## Ir al cofre: a por semilla (SEED) o a dejar lo cosechado (UNLOAD).
func _go_chest(phase: Phase, chest: Storage) -> void:
	_chest = chest
	_phase = phase


func _at_chest(delta: float) -> Array:
	if not is_instance_valid(_chest) or not _chest.is_inside_tree():
		_phase = Phase.SEEK
		return still()
	var state := walk(_chest.global_position, CHEST_REACH, delta, _chest)
	if state == Walk.GOING:
		return [heading, SettlerWork.WALK_SPEED]
	if state == Walk.THERE:
		if _phase == Phase.SEED:
			var seed := ItemCatalog.get_item(Crops.seed_of(crop()))
			move(_chest.inventory, c.pack, seed, SEED_STOCK - carried(seed))
		else:
			_unload()
	_phase = Phase.SEEK
	_think_left = 0.0
	return still()


## Deja lo cosechado (salvo SEED_STOCK de su semilla): lo que se come, al comedero si no hay
## cocinero; lo demás, al cofre de labrar o a cualquiera con sitio.
func _unload() -> void:
	var seed_id := Crops.seed_of(crop())
	for id: StringName in _produce_ids():
		var data := ItemCatalog.get_item(id)
		if data == null:
			continue
		var keep := SEED_STOCK if id == seed_id else 0
		var amount := carried(data) - keep
		if amount > 0:
			_store_from_pack(data, amount)


func _store_from_pack(data: ItemData, amount: int) -> void:
	var feeder := food_drop(data)
	if feeder != null:
		amount -= move(c.pack, feeder.inventory, data, amount)
	if amount <= 0:
		return
	var chest := chest_with_room(chests(SettlerWork.JOB_IDS[SettlerWork.Job.FARM], true), data)
	if chest != null:
		move(c.pack, chest.inventory, data, amount)


## Lo que no le cabe en el morral, directo al cofre (si no, se pierde: no ha llegado a sacarlo).
func _store_direct(data: ItemData, amount: int) -> void:
	var feeder := food_drop(data)
	if feeder != null:
		amount = feeder.inventory.add_item(data, amount)
	if amount <= 0:
		return
	var chest := chest_with_room(chests(SettlerWork.JOB_IDS[SettlerWork.Job.FARM], true), data)
	if chest != null:
		chest.inventory.add_item(data, amount)


## Llenar los odres en el bebedero.
func _at_trough(delta: float) -> Array:
	if not is_instance_valid(_trough) or not _trough.is_inside_tree():
		_phase = Phase.SEEK
		return still()
	var state := walk(_trough.global_position, TROUGH_REACH, delta, _trough)
	if state == Walk.GOING:
		return [heading, SettlerWork.WALK_SPEED]
	if state == Walk.THERE:
		_water += _trough.take(capacity() - _water)
	_phase = Phase.SEEK
	_think_left = 0.0
	return still()


# --- Lejos ----------------------------------------------------------------------------------------

func away(delta: float, _hour: float) -> void:
	w.status = SettlerWork.Status.AWAY
	_release()
	_phase = Phase.SEEK
	_away_left -= delta * w.pace()
	if _away_left > 0.0:
		return
	_away_left = AWAY_EVERY
	if _field == null or not is_instance_valid(_field):
		_field = _find_field()
	if _field == null:
		return
	var seed := ItemCatalog.get_item(Crops.seed_of(crop()))
	var done := 0
	for key: Vector2i in _plan():
		if done >= AWAY_CELLS:
			break
		if not _field.cells.has(key):
			continue
		_cell = key
		if _field.ripe(key):
			_harvest_cell()
			done += 1
		if _field.empty(key) and seed != null:
			if carried(seed) <= 0:
				var source := _seed_chest(seed)
				if source != null:
					move(source.inventory, c.pack, seed, SEED_STOCK)
			if carried(seed) > 0 and _field.sow(key, crop()):
				c.pack.remove_item(seed, 1)
				done += 1
		if _field.thirsty(key) and capacity() > 0:
			if _water <= 0:
				var trough := _trough_with_water()
				if trough != null:
					_water += trough.take(capacity())
			if _water > 0 and _field.water(key):
				_water -= 1
				done += 1
	if _produce() > 0:
		_unload()


# --- El campo y su plan ---------------------------------------------------------------------------

## El campo de su zona: el que tenga una celda más cerca de su centro (dentro del radio); null si
## aún no hay (lo empieza el primer azadazo).
func _find_field() -> CropField:
	var middle := center()
	var shape := _shape()
	var best: CropField
	var best_d := INF
	for node in c.get_tree().get_nodes_in_group(CropField.GROUP):
		var field := node as CropField
		if field == null or field.is_queued_for_deletion():
			continue
		for key: Vector2i in field.cells:
			var at := field.cell_center(key)
			if not shape.has(at, CropField.CELL):
				continue
			var d := at.distance_to(middle)
			if d < best_d:
				best = field
				best_d = d
	return best


## Las celdas de su zona: las de la rejilla de su campo (o de la que empezará en el centro) con el
## centro dentro de ella, de la más cercana al centro a la más lejana, como mucho MAX_CELLS, y que
## quepan en el campo. Se guarda PLAN_EVERY s.
func _plan() -> Array:
	var field_id := _field.get_instance_id() if _field != null and is_instance_valid(_field) else 0
	var now := SettlerWork._now()
	if field_id == _plan_field and now < _plan_until:
		return _plan_cache
	_plan_cache = _make_plan()
	_plan_field = field_id
	_plan_until = now + PLAN_EVERY
	return _plan_cache


func _make_plan() -> Array:
	var middle := center()
	var shape := _shape()
	var origin_key := _field.key_of(middle) if _field != null else Vector2i.ZERO
	var span := ceili(shape.bound() / CropField.CELL)
	var out: Array = []
	for dx in range(-span, span + 1):
		for dz in range(-span, span + 1):
			var key := origin_key + Vector2i(dx, dz)
			var at := _field.cell_center(key) if _field != null else _virtual_center(key)
			if not shape.has(at):
				continue
			if _field != null and not _field.cells.has(key) and not _field._fits(key):
				continue
			out.append(key)
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return Vector2(a - origin_key).length_squared() < Vector2(b - origin_key).length_squared())
	if out.size() > MAX_CELLS:
		out.resize(MAX_CELLS)
	return out


## Sin campo aún: dónde caería el centro de [key] en el que empezaría en el centro de la zona.
func _virtual_center(key: Vector2i) -> Vector3:
	var middle := center()
	var up := _up_at(middle)
	var x := _along(up)
	var z := x.cross(up)
	return middle + x * key.x * CropField.CELL + z * key.y * CropField.CELL


## Su zona; la redonda, de MAX_RADIUS m como mucho.
func _shape() -> WorkArea:
	var shape := w.area()
	if not shape.is_rect():
		shape.radius = minf(shape.radius, MAX_RADIUS)
	return shape


## El centro de la celda en la que trabaja (mundo), o INF.
func _cell_world() -> Vector3:
	if _field != null and is_instance_valid(_field):
		return _field.cell_center(_cell)
	if _phase == Phase.TILL:
		return _virtual_center(_cell)
	return Vector3.INF


func _up_at(point: Vector3) -> Vector3:
	return (point - c._terrain.global_position).normalized()


## Hacia dónde van los surcos de un campo nuevo: hacia su base (en el plano), si la tiene.
func _along(up: Vector3) -> Vector3:
	# En una zona rectangular, a lo largo de ella: así las celdas quedan alineadas con su borde.
	var shape := w.area()
	if shape.is_rect():
		return shape.x.slide(up).normalized()
	var toward := (c._terrain.global_transform * c.base - center()) if c.base.is_finite() else Vector3.ZERO
	toward -= up * toward.dot(up)
	return toward.normalized() if toward.length_squared() > 0.01 else TerrainLeveling.frame(up).x


## Si bajo [center] es roca, hielo o mena (donde la azada rebota).
func _rocky(center_at: Vector3, up: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(center_at + up * 1.5, center_at - up * 1.5, PhysicsLayers.WORLD)
	query.exclude = [c.get_rid()]
	var hit := c.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or not hit.collider is VoxelLodTerrain:
		return false
	var terrain := hit.collider as VoxelLodTerrain
	var planet_root: Node3D = c._player.get("planet") if c._player != null and is_instance_valid(c._player) else null
	return TerrainLeveling._is_rock(terrain, TerrainLeveling._tool(terrain), hit, planet_root, up)


## Sin nada en la mano: siembra, riega, cosecha y va a los cofres y al bebedero con las manos libres.
## Tras arar llevaría la azada a la vista un rato (Companion.ARMED_TIME) y, en cuanto le cambia el
## morral, Companion.refresh_weapon le pone en la mano lo que más daño hace (el pico, el hacha...).
func _free_hands() -> void:
	c._armed_left = 0.0
	if c._tool != null:
		c._tool.visible = false


# --- Lo que lleva ---------------------------------------------------------------------------------

## La mejor azada del morral, o null.
func _hoe() -> ItemData:
	return best_in_pack(func(data: ItemData) -> float:
		return 1.0 + data.harvest_multiplier if TerrainLeveling.levels(data) else 0.0)


## Los tragos que caben en los odres de su morral.
func capacity() -> int:
	var total := 0
	for item in c.pack.get_all_items():
		var container := item.data.get_trait(WaterContainerTrait) as WaterContainerTrait if item != null else null
		if container != null:
			total += container.capacity * item.quantity
	return total


## Lo que da el campo (Crops.DATA yield), por id.
func _produce_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for crop_id: StringName in Crops.LIST:
		for entry: Array in Crops.of(crop_id)["yield"]:
			if not out.has(StringName(entry[0])):
				out.append(StringName(entry[0]))
	return out


## Cuánto lleva de lo cosechado (sin contar la semilla que se guarda).
func _produce() -> int:
	var seed_id := Crops.seed_of(crop())
	var total := 0
	for id: StringName in _produce_ids():
		var data := ItemCatalog.get_item(id)
		if data != null:
			total += maxi(carried(data) - (SEED_STOCK if id == seed_id else 0), 0)
	return total


## El cofre al que llevar lo cosechado (el de labrar, o cualquiera con sitio), o null.
func _unload_chest() -> Storage:
	for id: StringName in _produce_ids():
		var data := ItemCatalog.get_item(id)
		if data == null or carried(data) <= 0:
			continue
		var chest := food_drop(data)
		if chest == null:
			chest = chest_with_room(chests(SettlerWork.JOB_IDS[SettlerWork.Job.FARM], true), data)
		if chest != null:
			return chest
	return null


## Un cofre de la base con semilla de su cultivo, o null.
func _seed_chest(seed: ItemData) -> Storage:
	if seed == null:
		return null
	for chest in chests():
		if chest.inventory.get_item_count(seed) > 0:
			return chest
	return null


## El bebedero de la base con agua más cercano, o null.
func _trough_with_water() -> WaterTrough:
	var home := w.home()
	if not home.is_finite():
		return null
	for trough in WaterTrough.around(c.get_tree(), home, w.chest_reach(), c.global_position):
		if trough.water > 0:
			return trough
	return null


# --- Reservas -------------------------------------------------------------------------------------

func _key(cell: Vector2i) -> String:
	var id := _field.get_instance_id() if _field != null and is_instance_valid(_field) else 0
	return "%d:%d:%d" % [id, cell.x, cell.y]


func _taken(cell: Vector2i) -> bool:
	var who: Variant = _claims.get(_key(cell))
	return who != null and who != c and is_instance_valid(who)


func _claim(cell: Vector2i) -> void:
	_claims[_key(cell)] = c


func _release() -> void:
	for key: String in _claims.keys():
		if _claims[key] == c or not is_instance_valid(_claims[key]):
			_claims.erase(key)


## Entre una cosa y otra (SettlerDuties).
func can_switch() -> bool:
	return _phase == Phase.SEEK
