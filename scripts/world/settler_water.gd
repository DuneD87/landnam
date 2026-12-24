class_name SettlerWater extends SettlerTask

## El colono aguador: llena de agua dulce los barriles de agua y los bebederos de la base (WaterTrough),
## antes los barriles que estén por debajo de la mitad, que son de los que beben los colonos. Necesita odres en el
## morral (WaterContainerTrait): lleva los tragos que caben en todos (capacity × cuántos). Si la base
## tiene un pozo con agua (Well), la saca de él; si no, busca la orilla de agua dulce más cercana de su
## zona (find_shore: ríos, lagos y charcas; el mar no vale). Va hasta ella o hasta el brocal, llena los
## odres en FILL_TIME s (del pozo, lo que tenga) y los vacía en el que más falta le haga (_trough). Con
## todos llenos espera junto a ellos y vuelve a mirar cada FULL_RECHECK s. Sin odre, sin barril ni bebedero o
## sin agua dulce en su zona, parado.
##
## Lejos del jugador, si ya había encontrado su orilla o la base tiene pozo, echa en ellos lo que
## lleva una vez cada AWAY_TRIP s (del pozo, lo que tenga). Lo que lleva en los odres al guardar se guarda con su oficio. Ver docs/villagers.md.

enum Phase {SEEK, FILL, POUR}

const FILL_TIME := 6.0
const AWAY_TRIP := 120.0
const SPOT_REACH := 1.2
const POUR_REACH := 1.5
const FULL_RECHECK := 20.0

var _phase := Phase.SEEK
## Donde se pone y el agua a la que mira (marco del terreno), o Vector3.INF.
var _spot := Vector3.INF
var _water := Vector3.INF
## Los tragos que lleva en los odres.
var _carry := 0
var _fill_left := 0.0
var _seek_left := 0.0
var _empty_seeks := 0
var _owed := 0.0
## Sin orilla a la vista y con la zona sin cargar: va hacia ella (toward_zone). Y, lejos, si el mapa dice
## que en la zona hay agua dulce (map_water; -1: sin mirar).
var _to_zone := false
var _map_wet := -1
## El pozo del que saca el agua ahora y dónde se pone para sacarla (mundo).
var _well: Well
var _well_spot := Vector3.INF


func describe() -> String:
	var what := c.tr("SETTLER_JOB_WATER")
	match w.status:
		SettlerWork.Status.AWAY:
			return c.tr("SETTLER_AWAY") % [what, w.gathered]
	return c.tr("SETTLER_WORKING") % [what, w.gathered]


func save_data() -> Dictionary:
	var out := {}
	if _carry > 0:
		out.carry = _carry
	if _spot.is_finite():
		out.spot = [_spot.x, _spot.y, _spot.z]
		out.water = [_water.x, _water.y, _water.z]
	return out


func restore(data: Dictionary) -> void:
	_carry = int(data.get("carry", 0))
	var spot: Array = data.get("spot", [])
	var water: Array = data.get("water", [])
	if spot.size() == 3 and water.size() == 3:
		_spot = Vector3(spot[0], spot[1], spot[2])
		_water = Vector3(water[0], water[1], water[2])
	if _carry > 0:
		_phase = Phase.POUR


func step(delta: float) -> Array:
	var room := capacity()
	if room <= 0:
		w.block("SETTLER_NEED_SKIN")
		return still()
	_carry = mini(_carry, room)
	var trough := _trough()
	if trough == null:
		if not _has_trough():
			return still()
		# Todos llenos: espera y vuelve a mirar.
		w.rest_done()
		w._seek_left = SettlerWork._now() + FULL_RECHECK
		return still()
	w.status = SettlerWork.Status.WORKING
	if _phase == Phase.POUR or _carry >= room:
		return _pouring(delta, trough)
	var well := _source_well()
	if well != null:
		return _at_well(delta, well, room)
	if not _spot.is_finite():
		return _seek(delta)
	var to_world := c._terrain.global_transform
	var state := walk(to_world * _spot, SPOT_REACH, delta, self)
	if state == Walk.GOING:
		return [heading, SettlerWork.WALK_SPEED]
	if state == Walk.GAVE_UP:
		# No llega a esa orilla: busca otra.
		_spot = Vector3.INF
		return still()
	c._face(to_world * _water - c.global_position, delta)
	_phase = Phase.FILL
	if _fill_left <= 0.0:
		_fill_left = FILL_TIME
	_fill_left -= delta * w.pace()
	if _fill_left <= 0.0:
		_carry = room
		_phase = Phase.POUR
	return still()


## Saca el agua del pozo [well]: va a su lado, llena los odres en FILL_TIME s con lo que tenga (hasta
## [room]) y pasa a echarla.
func _at_well(delta: float, well: Well, room: int) -> Array:
	if _well != well or not _well_spot.is_finite():
		_well = well
		_well_spot = well.draw_spot(c.global_position)
	var state := walk(_well_spot, SPOT_REACH, delta, well)
	if state == Walk.GOING:
		return [heading, SettlerWork.WALK_SPEED]
	if state == Walk.GAVE_UP:
		_well_spot = Vector3.INF
		return still()
	c._face(well.mouth_center(0.0) - c.global_position, delta)
	_phase = Phase.FILL
	if _fill_left <= 0.0:
		_fill_left = FILL_TIME
	_fill_left -= delta * w.pace()
	if _fill_left <= 0.0:
		_carry += well.take(room - _carry)
		if _carry > 0:
			_phase = Phase.POUR
	return still()


## El pozo con agua de la base (en campo, de cerca de la zona) más cercano a él, o null.
func _source_well() -> Well:
	var home := w.home()
	if not home.is_finite():
		return null
	for well in Well.around(c.get_tree(), home, w.chest_reach(), c.global_position):
		if well.sips() > 0:
			return well
	return null


func _pouring(delta: float, trough: WaterTrough) -> Array:
	_phase = Phase.POUR
	if _carry <= 0:
		_phase = Phase.SEEK
		return still()
	match walk(trough.global_position, POUR_REACH, delta, trough):
		Walk.GOING:
			return [heading, SettlerWork.WALK_SPEED]
		Walk.GAVE_UP:
			return still()
	c._face(trough.global_position - c.global_position, delta)
	var poured := trough.pour(_carry)
	_carry -= poured
	w.gathered += poured
	# Lo que no cabe se lo echa al siguiente; sin sitio en ninguno, lo tira y vuelve.
	if _carry > 0 and _trough() == null:
		_carry = 0
	if _carry <= 0:
		_phase = Phase.SEEK
	return still()


func _seek(delta: float) -> Array:
	if SettlerWork._now() < _seek_left:
		return _going_to_zone(delta)
	_seek_left = SettlerWork._now() + SettlerWork.SEEK_EVERY
	_to_zone = false
	var shore := find_shore(true)
	if not shore.is_empty():
		_spot = shore[0]
		_water = shore[1]
		_empty_seeks = 0
		return still()
	# Con el terreno de la zona sin cargar no se ve el agua: va hacia ella, y no se da por seca hasta
	# verla tres veces.
	if not w._zone_loaded():
		_empty_seeks = 0
		_to_zone = true
		return _going_to_zone(delta)
	_empty_seeks += 1
	if _empty_seeks >= SettlerWork.EMPTY_SEEKS:
		_empty_seeks = 0
		w.block("SETTLER_NO_FRESH_WATER")
		w._seek_left = SettlerWork._now() + SettlerWork.DONE_RECHECK
		_seek_left = w._seek_left
	return still()


func _going_to_zone(delta: float) -> Array:
	var going := toward_zone(delta) if _to_zone else []
	return going if not going.is_empty() else still()


func away(delta: float, _hour: float) -> void:
	var room := capacity()
	if room <= 0:
		w.block("SETTLER_NEED_SKIN")
		return
	if not _has_trough():
		return
	w.status = SettlerWork.Status.AWAY
	var well := _source_well()
	# Sin haber visto la orilla, le vale con que el mapa diga que en su zona hay un río o un lago.
	if well == null and not _spot.is_finite():
		if _map_wet < 0:
			_map_wet = int(map_water(true))
		if _map_wet == 0:
			return
	_owed += delta * w.pace() / AWAY_TRIP
	if _owed < 1.0:
		return
	_owed -= 1.0
	if well != null:
		# Del pozo, solo lo que cabe en los bebederos: lo demás se quedaría en él.
		var space := 0
		for trough in troughs():
			space += trough.room()
		_carry = well.take(mini(room, space))
	else:
		_carry = room
	var order := troughs()
	order.sort_custom(func(a: WaterTrough, b: WaterTrough) -> bool: return _need(a) > _need(b))
	for trough in order:
		var poured := trough.pour(_carry)
		_carry -= poured
		w.gathered += poured
	_carry = 0
	_phase = Phase.SEEK


## Los tragos que caben en los odres de su morral.
func capacity() -> int:
	var total := 0
	for item in c.pack.get_all_items():
		var container := item.data.get_trait(WaterContainerTrait) as WaterContainerTrait if item != null else null
		if container != null:
			total += container.capacity * item.quantity
	return total


## Los barriles de agua y los bebederos de la base (en campo, los de cerca de la zona), del más cercano a él.
func troughs() -> Array[WaterTrough]:
	var home := w.home()
	if not home.is_finite():
		return []
	return WaterTrough.around(c.get_tree(), home, w.chest_reach(), c.global_position)


## Adónde llevar el agua: a un barril por debajo de la mitad o, sin ninguno, al que tiene más sitio (y de
## ellos el más cercano). Null si están todos llenos.
func _trough() -> WaterTrough:
	var best: WaterTrough
	for trough in troughs():
		if w.can_visit(trough) and trough.room() > 0 and (best == null or _need(trough) > _need(best)):
			best = trough
	return best


## Cuánta falta le hace el agua a [trough]: su sitio y, antes que nada, si es un barril medio vacío.
static func _need(trough: WaterTrough) -> int:
	var low := trough.is_barrel() and trough.water * 2 < WaterTrough.CAPACITY
	return trough.room() + (WaterTrough.CAPACITY if low else 0)


## Si hay algún barril de agua o bebedero en la base; si no, parado.
func _has_trough() -> bool:
	if not troughs().is_empty():
		return true
	w.block("SETTLER_NO_TROUGH")
	return false


## Entre una cosa y otra (SettlerDuties).
func can_switch() -> bool:
	return _phase == Phase.SEEK
