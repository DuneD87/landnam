class_name CompanionDeath
extends CompanionPart

## Morir: el saco con lo que llevaba, sus restos (o hundirse, si se lo llevan al fondo) y el aviso.

## Muerto: si sus restos no llegan a montarse (NpcDevouring), se queda en el suelo GONE_TIME s y se va.
const GONE_TIME := 60.0
## Arrastrado al fondo (drag_under): lo que tarda en irse y lo deprisa que se hunde (m/s), forcejeando
## de lado a lado SINK_THRASH m.
const SINK_TIME := 2.2
const SINK_SPEED := 1.6
const SINK_THRASH := 0.25

## Lo que le queda en el suelo (s).
var _gone_left := 0.0
## Hundiéndose (drag_under): lo que le queda (s).
var _sink_left := 0.0


## Nadando, se lo lleva al fondo [killer] (un esbirro: Minion._try_snatch): muere sin dejar cuerpo, se
## hunde forcejeando SINK_TIME s y desaparece. Falso si no está nadando o ya está muerto.
func drag_under(killer: Node3D) -> bool:
	if _c.dead or not _c._swimming or killer == null:
		return false
	die(null, false, true)
	return true


## Un paso muerto: sus restos en el suelo, hasta que se va.
func step(up: Vector3, delta: float) -> void:
	_gone_left -= delta
	_c._move(Vector3.ZERO, 0.0, up, delta)
	_c._pose(up)
	if _gone_left <= 0.0:
		_c.queue_free()


## Si se lo están llevando al fondo.
func is_sinking() -> bool:
	return _sink_left > 0.0


## Hundiéndose: baja y forcejea hasta perderse de vista; luego se va.
func sink(up: Vector3, delta: float) -> void:
	_sink_left -= delta
	var side := _c.global_basis.x.slide(up).normalized()
	var thrash := sin(_sink_left * 19.0) * SINK_THRASH * clampf(_sink_left / SINK_TIME, 0.0, 1.0)
	_c.global_position += (-up * SINK_SPEED + side * thrash * 6.0) * delta
	if _sink_left <= 0.0:
		_c.queue_free()


## Muere: a manos de [killer] (una fiera; si come carne, se lo come: NpcDevouring), aplastado
## ([crushed]) o arrastrado al fondo ([taken], drag_under: sin cuerpo). Lo que lleva en el morral queda en
## un saco junto a él (DeathLoot.spawn_for); lo puesto, en el cuerpo. En cuanto sus restos ocupan su
## sitio, se va.
func die(killer: NPCController, crushed := false, taken := false) -> void:
	if _c.dead:
		return
	_c.dead = true
	_drop_everything()
	_c.hurtbox.set_enabled(false)
	_c.health.health = 0.0
	_c.health.health_changed.emit(_c.health.health, _c.health.max_health)
	_gone_left = GONE_TIME
	_c.collision_layer = 0
	# Sus restos los llevan otros (NpcDevouring), con sus mallas y su esqueleto.
	_c.detail.release()
	_c.play(CompanionWounds.ANIM_DOWN, 0.1)
	_leave_loot()
	if taken:
		_sink_left = SINK_TIME
		_c.shape.disabled = true
		_c.velocity = Vector3.ZERO
		_c.play(Companion.ANIM_SWIM, 0.1)
	else:
		var skeleton := _c.model.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
		NpcDevouring.begin(_c, skeleton, _c.model, killer, -_c.up_direction * _c.gravity,
			StringName(_c.resident.get("sex", &"")) == &"female", _c.queue_free)
	var news := "SETTLER_CRUSHED" if crushed else ("SETTLER_DIED" if _c.is_settler() else "COMPANION_DIED")
	_c.notify(_c.tr(news) % _name())


## Deja lo que estuviera haciendo.
func _drop_everything() -> void:
	_c.wounds.downed_by = null
	_c.leisure.clear()
	_c.seating.stand_up()
	_c.climb.end(false)
	_c.work.stop()
	_c.sleep.wake()
	_c.hands.put_down()
	_c.fight.target = null
	_c.chatting = false
	_c.fight.attack_left = 0.0
	_c.wounds.down_left = 0.0


## Lo del morral, en un saco.
func _leave_loot() -> void:
	var content: Array[InventoryItem] = []
	for item in _c.pack.get_all_items():
		if item != null:
			content.append(item)
	_c.pack.clear()
	DeathLoot.spawn_for(_c.get_tree().current_scene, _name(), content, _c.global_transform)


func _name() -> String:
	return String(_c.resident.get("name", ""))
