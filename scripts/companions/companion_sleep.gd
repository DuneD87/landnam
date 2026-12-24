class_name CompanionSleep
extends CompanionPart

## Dormir en la base: qué petate es el suyo, acostarse, apoyarse en él y levantarse.

## El petate que ha hecho suyo (entity_id), o "": duerme siempre en él mientras esté.
var bed_id := ""
## El petate en el que duerme o al que va a dormir, o null.
var bed: Bedroll
## Acostarse, dormir y levantarse (las animaciones encadenadas); y lo que falta para volver a apoyarse
## en el petate, dormido y quieto (s).
var routine: SleepRoutine
var _fit_left := 0.0


## Se tumba en su petate (si aún está) o donde está.
func lie_down() -> void:
	_c.life.chore = CompanionLife.Chore.SLEEP
	_c.shape.disabled = true
	_c.velocity = Vector3.ZERO
	routine.lie_down()
	_c.anim = &""
	_fit_left = 0.0
	if _bed_there():
		_c.global_position = bed.global_position + _c.up_at(bed.global_position) * Villager.BED_HEIGHT
		_c._forward = _c._tangent(bed.global_basis.z)
		_c.reset_physics_interpolation()


## Un paso acostado: al acabar la noche ([night]) se despereza. Cierto cuando ya se ha levantado.
func update(delta: float, night: bool) -> bool:
	_fit_left -= delta
	routine.update(delta)
	if routine.done():
		wake()
		return true
	if not night and routine.asleep():
		routine.get_up()
	return false


func _bed_there() -> bool:
	return bed != null and is_instance_valid(bed) and bed.is_inside_tree()


## Los pies de su petate (mundo).
func bed_foot() -> Vector3:
	return bed.global_position + bed.global_basis.z * SettlementVillage.BED_FOOT


## Acostado: se apoya en el petate (o en el suelo) con la pose que se ve (Villager.bed_fit). Cambiando de
## pose, a cada una; dormido y quieto, de vez en cuando.
func on_skeleton_updated() -> void:
	_c.gear.place()
	if not _c.life.is_asleep():
		return
	if not routine.settling():
		if _fit_left > 0.0:
			return
		_fit_left = Villager.BED_FIT_EVERY
	_c.global_position += _c.up_direction * Villager.bed_fit(_c.model, _c.up_direction)


## Se levanta: de pie a los pies del petate.
func wake() -> void:
	if not _c.life.is_asleep():
		return
	routine.reset()
	_c.life.rest(CompanionLife.Chore.STAND, 2.0)
	_c.shape.disabled = false
	if _bed_there():
		_c.global_position = bed_foot() + _c.up_at(bed.global_position) * 0.05
		_c.reset_physics_interpolation()
	bed = null


## Si tiene dónde dormir: el petate en que duerme o uno libre cerca de su base (si no, en el suelo).
func has_bed() -> bool:
	return _bed_there() or (_c.base.is_finite() and _free_bed() != null)


## El petate en que duerme o el que le tocaría esta noche, o null.
func tonight() -> Bedroll:
	return bed if _bed_there() else _free_bed()


## El petate más cercano a la base que no use otro compañero, o null.
func _free_bed() -> Bedroll:
	var center := _c.to_world(_c.base)
	var taken := {}
	var owned := {}
	for node in _c.get_tree().get_nodes_in_group(Companion.GROUP):
		var other := node as Companion
		if other == null or other == _c:
			continue
		if other.sleep.bed != null:
			taken[other.sleep.bed] = true
		if other.sleep.bed_id != "" and other.mode == Companion.Mode.SETTLE and not other.dead:
			owned[other.sleep.bed_id] = true
	var best: Bedroll
	var best_distance := Companion.BASE_RADIUS
	for node in _c.get_tree().get_nodes_in_group(Bedroll.GROUP):
		var found := node as Bedroll
		if found == null or not found.is_inside_tree() or found.is_queued_for_deletion() or taken.has(found):
			continue
		var d := found.global_position.distance_to(center)
		if found.entity_id == bed_id and bed_id != "" and d < Companion.BASE_RADIUS:
			return found
		if owned.has(found.entity_id):
			continue
		if d < best_distance:
			best = found
			best_distance = d
	return best


## Su petate de siempre: el que hizo suyo o, si ya no está, otro de los que no son de nadie (y lo hace suyo).
func own_bed() -> Bedroll:
	var found := _free_bed()
	bed_id = found.entity_id if found != null else ""
	return found


## Si tiene un petate suyo en la base.
func has_own_bed() -> bool:
	return bed_id != "" and PlacedStructure.with_id(_c.get_tree(), Bedroll.GROUP, bed_id) != null
