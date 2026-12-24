class_name SettlerErrand extends SettlerTask

## Un recado de la jornada (SettlerDuties) por las herramientas: ir al cofre de herramientas a coger lo
## que le falta y dejar lo que no le vale (CHEST), o ir hasta el jugador a pedírselo (ASK: se lo dice en
## la barra y espera ASK_WAIT s mirándolo; se le da hablándole, en su morral). Lo anda SettlerWork.step
## antes que su oficio. Ver docs/villagers.md (La jornada).

enum Kind {CHEST, ASK}

const CHEST_REACH := 1.8
const PLAYER_REACH := 2.6
const ASK_WAIT := 25.0

var kind := Kind.CHEST
var chest: Storage
var tools: Array[StringName] = []
var keep: Array[StringName] = []
var tool := &""
## Al cofre: coger también un arco con flechas (el cazador; SettlerTools.take_bow).
var bow := false
var _said := false
var _left := ASK_WAIT


static func to_chest(work: SettlerWork, where: Storage, wanted: Array[StringName], kept: Array[StringName],
		with_bow := false) -> SettlerErrand:
	var errand := SettlerErrand.new(work)
	errand.bow = with_bow
	errand.kind = Kind.CHEST
	errand.chest = where
	errand.tools = wanted
	errand.keep = kept
	return errand


static func to_player(work: SettlerWork, wanted: StringName) -> SettlerErrand:
	var errand := SettlerErrand.new(work)
	errand.kind = Kind.ASK
	errand.tool = wanted
	return errand


func step(delta: float) -> Array:
	if kind == Kind.CHEST:
		return _to_chest(delta)
	return _ask(delta)


func _to_chest(delta: float) -> Array:
	if not SettlerWork._valid(chest):
		w.duties.errand_done()
		return still()
	match walk(chest.global_position, CHEST_REACH, delta, chest):
		Walk.GOING:
			return [heading, SettlerWork.WALK_SPEED]
		Walk.THERE:
			if SettlerTools.swap(c, chest, tools, keep, bow) > 0:
				w.duties.recheck_bow()
	w.duties.errand_done()
	return still()


func _ask(delta: float) -> Array:
	var player := c._player
	var home := w.home()
	if player == null or not is_instance_valid(player) or not home.is_finite() \
			or player.global_position.distance_to(home) > SettlerDuties.ASK_REACH or SettlerTools.has(c, tool):
		w.duties.errand_done()
		return still()
	if not _said:
		match walk(player.global_position, PLAYER_REACH, delta, player):
			Walk.GOING:
				return [heading, Companion.WALK_SPEED]
		_said = true
		var job := c.tr(SettlerOrders.name_of(w.job, w.shift)).to_lower()
		c.notify(c.tr("SETTLER_NOTICE") % [String(c.resident.get("name", "")),
			c.tr("SETTLER_ASK_TOOL_ME") % [SettlerTools.name_of(tool, c), job]])
	_left -= delta
	c._face(c._tangent(player.global_position - c.global_position), delta)
	if _left <= 0.0:
		w.duties.errand_done()
	return still()
