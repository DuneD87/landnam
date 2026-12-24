class_name CompanionFalls
extends CompanionPart

## Los árboles que caen cerca: si se da cuenta y está en su camino, sale corriendo; si iba a meterse, espera
## fuera.

## Un árbol que cae (FallingTree.HAZARD, mientras cae): se da cuenta seguro (HEAR_SURE_CHANCE) a menos de
## HEAR_SURE m del tocón, y cada vez menos hasta HEAR_RANGE m; dormido, la mitad. Si está en su camino (a menos de
## su anchura más FLEE_MARGIN m del tronco, y no detrás del tocón), tras FLEE_REACT s lo deja todo (el
## golpe a medias, la pelea) y sale ya a la carrera por lo más corto: de lado o detrás del tocón, hasta
## quedar FLEE_EXTRA m fuera; si en FLEE_TIME s no lo ha conseguido, lo deja. Un árbol tarda de 2,3 s
## (6 m) a 3,4 s (15 m) en caer: no hay tiempo para más.
const HEAR_SURE := 20.0
const HEAR_RANGE := 50.0
const HEAR_SURE_CHANCE := 0.95
const FLEE_MARGIN := 0.6
const FLEE_EXTRA := 0.8
const FLEE_REACT := Vector2(0.15, 0.45)
const FLEE_TIME := 5.0
## Dónde estará dentro de esto (s), andando como anda: si va a meterse en su camino, se para fuera.
const LOOK_AHEAD := 0.8

## Adónde corre (marco del terreno), o INF; lo que tarda en reaccionar y lo que le queda para llegar.
var refuge := Vector3.INF
var _wait := 0.0
var _left := 0.0
## Si se ha dado cuenta de cada árbol que cae (instance_id -> bool: se decide una vez por árbol).
var _heard := {}
## El árbol que espera a que caiga, parado fuera de su camino (iba a meterse), o null.
var hold_for: FallingTree


## Cada paso: mira los árboles que caen y, si ha oído uno y ya ha reaccionado, se levanta (de la bancada,
## del petate) para correr.
func watch(up: Vector3, delta: float) -> void:
	_look_around()
	if refuge.is_finite() and _wait > 0.0:
		_wait -= delta
		if _wait <= 0.0:
			_start(up)


## Si está corriendo a apartarse.
func is_running() -> bool:
	return refuge.is_finite() and _wait <= 0.0


## Los árboles que caen ahora (FallingTree.HAZARD). De cada uno decide una vez si se da cuenta
## (hear_chance; al que lo tala no le hace falta: ya se aparta). Si se ha dado cuenta y está en su camino,
## se aparta (dodge); si no está pero va a meterse (donde estará en LOOK_AHEAD s), se para fuera hasta que
## caiga (hold_for).
func _look_around() -> void:
	var falling := _c.get_tree().get_nodes_in_group(FallingTree.HAZARD)
	if falling.is_empty():
		_heard.clear()
		hold_for = null
		return
	if hold_for != null and (not is_instance_valid(hold_for) or not hold_for.is_in_group(FallingTree.HAZARD)):
		hold_for = null
	if refuge.is_finite():
		return
	for node in falling:
		var tree := node as FallingTree
		if tree == null or tree._chopper == _c or not _hears(tree):
			continue
		if dodge(tree.hazard_a, tree.hazard_b, tree.hazard_half):
			hold_for = null
			return
		var ahead := _c.global_position + _c.velocity.slide(_c.up_direction) * LOOK_AHEAD
		if _in_path(tree.hazard_a, tree.hazard_b, tree.hazard_half, ahead):
			hold_for = tree
			return


## Si se ha dado cuenta de que cae [tree].
func _hears(tree: FallingTree) -> bool:
	var id := tree.get_instance_id()
	if not _heard.has(id):
		var chance := hear_chance(_c.global_position.distance_to(tree.hazard_a), _c.life.is_asleep())
		_heard[id] = _c.rng.randf() < chance
	return _heard[id]


## Lo probable que es oír caer un árbol a [distance] m (dormido, [asleep], la mitad).
static func hear_chance(distance: float, asleep: bool) -> float:
	var chance := HEAR_SURE_CHANCE if distance <= HEAR_SURE \
		else remap(minf(distance, HEAR_RANGE), HEAR_SURE, HEAR_RANGE, HEAR_SURE_CHANCE, 0.0)
	return chance * (0.5 if asleep else 1.0)


## Si [at] está en el camino del árbol que cae de [a] a [b] con [half] m a cada lado (no detrás del
## tocón ni más allá de la punta con su copa).
func _in_path(a: Vector3, b: Vector3, half: float, at: Vector3) -> bool:
	var up := _c.up_direction
	var axis := (b - a).slide(up)
	var length := axis.length()
	if length < 0.1:
		return false
	var dir := axis / length
	var rel := (at - a).slide(up)
	var t := rel.dot(dir)
	if t < -half * 0.5 or t > length + half:
		return false
	return (rel - dir * t).length() <= half + Villager.BODY_RADIUS + FLEE_MARGIN


## Si está en el camino del árbol que cae (_in_path), echa a correr para salirse. Falso si no
## estaba en su camino.
func dodge(a: Vector3, b: Vector3, half: float) -> bool:
	if not _in_path(a, b, half, _c.global_position):
		return false
	var up := _c.up_direction
	var axis := (b - a).slide(up)
	var dir := axis.normalized()
	var rel := (_c.global_position - a).slide(up)
	var t := rel.dot(dir)
	var side := rel - dir * t
	var reach := half + Villager.BODY_RADIUS + FLEE_MARGIN
	var away := side.normalized()
	if side.length() <= 0.05:
		away = dir.cross(up).normalized() * (1.0 if _c.rng.randf() < 0.5 else -1.0)
	# Por lo más corto: de lado o, cerca de la base, detrás del tocón.
	var sideways := reach - side.length()
	var backwards := t + half * 0.5 + Villager.BODY_RADIUS
	var spot := a + dir * clampf(t, 0.0, axis.length()) + away * (reach + FLEE_EXTRA)
	if backwards < sideways:
		spot = a + side - dir * (half * 0.5 + Villager.BODY_RADIUS + FLEE_EXTRA)
	refuge = _c.to_terrain(spot)
	_wait = _c.rng.randf_range(FLEE_REACT.x, FLEE_REACT.y)
	_left = FLEE_TIME
	return true


## Reacciona al árbol que cae: lo deja todo (sentado, dormido, el golpe de trabajo a medias, la pelea)
## y sale ya a la carrera, sin ir acelerando.
func _start(up: Vector3) -> void:
	_c.seating.stand_up()
	_c.sleep.wake()
	_c.life.chore = CompanionLife.Chore.STAND
	_c.work.interrupt()
	_c.defense.lower()
	_c.bow.cancel()
	_c.fight.cut_swing()
	_c.wounds.flinch_left = 0.0
	_c.fight.stand_down()
	_c.chatting = false
	var heading := _c._tangent(_c.to_world(refuge) - _c.global_position)
	_c.velocity = heading * Companion.SPRINT_SPEED + up * _c.velocity.dot(up)
	_c.anim = &""


## Un paso corriendo a apartarse: derecho y a la carrera (no hay tiempo para buscar camino).
func step(delta: float) -> Array:
	_left -= delta
	var spot := _c.to_world(refuge)
	var to := (spot - _c.global_position).slide(_c.up_direction)
	if to.length() < 0.4 or _left <= 0.0:
		refuge = Vector3.INF
		return STILL
	return [_c._tangent(to), Companion.SPRINT_SPEED]
