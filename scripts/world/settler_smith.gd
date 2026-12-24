class_name SettlerSmith extends SettlerTask

## El colono herrero (SettlerWork.Job.SMITH, **Haz herramientas**): hace las herramientas que piden los
## colonos de su base (SettlerTools.pending) y no hay en el cofre de herramientas. Por cada una:
## 1. busca su receta (SettlerTools.recipe_for) y, si pide estación (el banco de piedra), la de la base;
## 2. coge de los cofres de la base lo que gasta la receta (GATHER, cofre a cofre);
## 3. la hace junto a la estación (o donde está, si es a mano) a golpes durante CRAFT_TIME s (CRAFT);
## 4. la deja en el cofre de herramientas (STORE) y avisa: quien la pidió irá a por ella.
## Si falta material, sin estación o sin cofre de herramientas, se queda parado diciendo qué. Sin
## pedidos, hace su vida (SettlerWork.rest_done). No necesita herramienta. Lejos del jugador hace una
## cada AWAY_EVERY s sin moverse, con lo de los cofres. Ver docs/villagers.md (La jornada).

enum Phase {SEEK, GATHER, CRAFT, STORE}

const REACH := 1.8
const STATION_REACH := 2.2
const CRAFT_TIME := 12.0
const HIT_SPEED := 1.1
const HIT_PAUSE := Vector2(0.3, 0.7)
const AWAY_EVERY := 90.0
const THINK_EVERY := 2.0

var _phase := Phase.SEEK
var _kind := &""
var _recipe: RecipeData
## Cuántas veces hace la receta de una sentada (SettlerTools.KINDS: batch), si hay material.
var _times := 1
var _station: Node3D
var _craft_left := 0.0
var _swing_left := 0.0
var _pause_left := 0.0
var _think_left := 0.0
var _away_left := AWAY_EVERY
var _made := 0


func describe() -> String:
	var what := c.tr("SETTLER_JOB_SMITH")
	match w.status:
		SettlerWork.Status.AWAY:
			return c.tr("SETTLER_AWAY") % [what, _made]
	if _phase != Phase.SEEK and _kind != &"":
		return c.tr("SETTLER_SMITH_MAKING") % SettlerTools.name_of(_kind, c)
	return c.tr("SETTLER_WORKING") % [what, _made]


func stop() -> void:
	_phase = Phase.SEEK


func paused() -> void:
	_swing_left = 0.0


func save_data() -> Dictionary:
	return {"made": _made} if _made > 0 else {}


func restore(data: Dictionary) -> void:
	_made = int(data.get("made", 0))
	w.gathered = _made


# --- Cerca ----------------------------------------------------------------------------------------

func step(delta: float) -> Array:
	w.status = SettlerWork.Status.WORKING
	match _phase:
		Phase.GATHER:
			return _gather(delta)
		Phase.CRAFT:
			return _craft(delta)
		Phase.STORE:
			return _store(delta)
	_think_left -= delta
	if _think_left > 0.0:
		return still()
	_think_left = THINK_EVERY
	_choose()
	return still()


## El siguiente pedido que se puede hacer; si no, por qué no.
func _choose() -> void:
	var order := _next_order()
	if order.is_empty():
		return
	_kind = order.kind
	_recipe = order.recipe
	_times = order.times
	_station = order.station
	_phase = Phase.GATHER


## {"kind", "recipe", "station", "times"} del primer pedido que se puede hacer, o {} (con el porqué en w).
func _next_order() -> Dictionary:
	var home := w.home()
	if not home.is_finite():
		return {}
	var pending := SettlerTools.pending(home, SettlerWork.CHEST_REACH)
	var tool_chests := SettlerTools.chests(c.get_tree(), home, SettlerWork.CHEST_REACH, c.global_position)
	var asked := {}
	for entry in pending:
		# Lo que ya está en el cofre de herramientas no hace falta: irá a por ello.
		if SettlerTools.find(tool_chests, entry.kind) == null:
			asked[entry.kind] = true
	if asked.is_empty():
		w.rest_done()
		return {}
	if tool_chests.is_empty():
		w.block("SETTLER_NEED_TOOL_CHEST")
		return {}
	var lacking := ""
	for kind: StringName in asked:
		var recipe := SettlerTools.recipe_for(kind)
		if recipe == null:
			continue
		var station: Node3D = null
		if recipe.station != &"":
			station = _find_station(recipe.station, home)
			if station == null:
				lacking = c.tr("SETTLER_SMITH_STATION") % Recipes.station_name(recipe.station).to_lower()
				continue
		var short := _short(recipe)
		if not short.is_empty():
			lacking = ", ".join(short)
			continue
		return {"kind": kind, "recipe": recipe, "station": station, "times": _batch(kind, recipe)}
	if lacking != "":
		w.block("SETTLER_SMITH_LACKS", [lacking])
	else:
		w.rest_done()
	return {}


func _find_station(id: StringName, home: Vector3) -> Node3D:
	var best: Node3D
	var best_d := INF
	for node in c.get_tree().get_nodes_in_group(Workstation.GROUP):
		var station := node as Workstation
		if station == null or station.item_id != id or not SettlerWork._valid(station) \
				or station.global_position.distance_to(home) > SettlerWork.CHEST_REACH or not w.can_visit(station):
			continue
		var d := station.global_position.distance_to(c.global_position)
		if d < best_d:
			best = station
			best_d = d
	return best


## Lo que falta para [recipe] entre su morral y los cofres de la base: ["3 de Madera", ...].
func _short(recipe: RecipeData) -> Array[String]:
	var out: Array[String] = []
	var from := chests()
	for id: StringName in recipe.inputs:
		var data := ItemCatalog.get_item(id)
		if data == null:
			continue
		var have := carried(data) + stock(from, data)
		var need := int(recipe.inputs[id])
		if have < need:
			out.append("%d %s" % [need - have, data.get_display_name()])
	return out


## Cuántas veces hace [recipe] de una sentada para la clase [kind]: su batch o las que dé el material.
func _batch(kind: StringName, recipe: RecipeData) -> int:
	var times := int(SettlerTools.KINDS[kind].get("batch", 1))
	var from := chests()
	for id: StringName in recipe.inputs:
		var data := ItemCatalog.get_item(id)
		var need := int(recipe.inputs[id])
		if data != null and need > 0:
			times = mini(times, (carried(data) + stock(from, data)) / need)
	return maxi(times, 1)


## Coge de los cofres lo que le falta para la receta, uno a uno.
func _gather(delta: float) -> Array:
	var wanted := _wanted()
	if wanted.is_empty():
		_phase = Phase.CRAFT
		_craft_left = CRAFT_TIME
		return still()
	var data: ItemData = wanted[0]
	var source: Storage
	for chest in chests():
		if chest.inventory.get_item_count(data) > 0:
			source = chest
			break
	if source == null:
		_phase = Phase.SEEK
		return still()
	match walk(source.global_position, REACH, delta, source):
		Walk.GOING:
			return [heading, SettlerWork.WALK_SPEED]
		Walk.GAVE_UP:
			_phase = Phase.SEEK
			return still()
	for need: ItemData in wanted:
		move(source.inventory, c.pack, need, int(_recipe.inputs[need.id]) * _times - carried(need))
	return still()


## Lo de la receta que aún no lleva.
func _wanted() -> Array[ItemData]:
	var out: Array[ItemData] = []
	for id: StringName in _recipe.inputs:
		var data := ItemCatalog.get_item(id)
		if data != null and carried(data) < int(_recipe.inputs[id]) * _times:
			out.append(data)
	return out


## Junto a la estación, a golpes; acabado, la hace (Recipes.craft) y va al cofre.
func _craft(delta: float) -> Array:
	if _station != null:
		if not SettlerWork._valid(_station):
			_phase = Phase.SEEK
			return still()
		match walk(_station.global_position, STATION_REACH, delta, _station):
			Walk.GOING:
				return [heading, SettlerWork.WALK_SPEED]
			Walk.GAVE_UP:
				_phase = Phase.SEEK
				return still()
		c._face(c._tangent(_station.global_position - c.global_position), delta)
	if not _wanted().is_empty():
		_phase = Phase.GATHER
		return still()
	_swing_left -= delta
	_pause_left -= delta
	_craft_left -= delta * w.pace()
	if _swing_left <= 0.0 and _pause_left <= 0.0:
		var move_data: Dictionary = MeleeMoveset.VERTICAL
		c.play_work(move_data.anim, HIT_SPEED)
		_swing_left = float(move_data.end) / HIT_SPEED
		c.set_busy(_swing_left)
		_pause_left = _swing_left + c.rng.randf_range(HIT_PAUSE.x, HIT_PAUSE.y)
	if _craft_left > 0.0:
		return still()
	if Recipes.craft(_recipe, c.pack, _times) < 0:
		_phase = Phase.SEEK
		return still()
	_phase = Phase.STORE
	return still()


## Lleva lo hecho al cofre de herramientas.
func _store(delta: float) -> Array:
	var result := ItemCatalog.get_item(_recipe.result)
	var home := w.home()
	var target: Array[Storage] = SettlerTools.chests(c.get_tree(), home, SettlerWork.CHEST_REACH, c.global_position) \
		if home.is_finite() else ([] as Array[Storage])
	target = target.filter(w.can_visit)
	if target.is_empty() or result == null:
		_phase = Phase.SEEK
		return still()
	var chest := target[0]
	match walk(chest.global_position, REACH, delta, chest):
		Walk.GOING:
			return [heading, SettlerWork.WALK_SPEED]
		Walk.GAVE_UP:
			return still()
	var stored := move(c.pack, chest.inventory, result, carried(result))
	if stored > 0:
		_made += 1
		w.gathered = _made
		c.notify(c.tr("SETTLER_SMITH_DONE") % [String(c.resident.get("name", "")), result.get_display_name()])
	_phase = Phase.SEEK
	_think_left = 0.0
	return still()


# --- Lejos ----------------------------------------------------------------------------------------

func away(delta: float, _hour: float) -> void:
	w.status = SettlerWork.Status.AWAY
	_away_left -= delta * w.pace()
	if _away_left > 0.0:
		return
	_away_left = AWAY_EVERY
	var order := _next_order()
	if order.is_empty():
		return
	w.status = SettlerWork.Status.AWAY
	var recipe: RecipeData = order.recipe
	var from := chests()
	for id: StringName in recipe.inputs:
		var data := ItemCatalog.get_item(id)
		var need := int(recipe.inputs[id]) * int(order.times) - carried(data)
		for chest in from:
			if need <= 0:
				break
			need -= move(chest.inventory, c.pack, data, need)
	if Recipes.craft(recipe, c.pack, int(order.times)) < 0:
		return
	var result := ItemCatalog.get_item(recipe.result)
	var home := w.home()
	var target := SettlerTools.chests(c.get_tree(), home, SettlerWork.CHEST_REACH, c.global_position)
	if not target.is_empty() and move(c.pack, target[0].inventory, result, carried(result)) > 0:
		_made += 1
		w.gathered = _made


## Entre una cosa y otra (SettlerDuties).
func can_switch() -> bool:
	return _phase == Phase.SEEK
