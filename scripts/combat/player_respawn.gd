class_name PlayerRespawn
extends CombatPart

## Reaparecer tras morir, en el último lecho o donde empezó la partida, y lo que de eso se guarda.

## Está reapareciendo.
var running: bool = false
## Invalida las esperas de una reaparición al cargar otra partida o iniciar la siguiente.
var _version := 0
## Último lecho en el que se ha empezado a dormir. Se resuelve por identidad al reaparecer.
var bed_id := ""
## Punto de reaparición cuando no queda un lecho válido: donde empezó la partida (canónico).
var _start: Variant = null
var _start_basis: Basis = Basis.IDENTITY


## Vuelve al último lecho usado (o al inicio de la partida si ya no está) con la
## vida y el aguante llenos, y calma a las criaturas que venían a por él.
func run() -> void:
	if running:
		return
	_version += 1
	var version := _version
	running = true
	await _combat.hud.fade_to_black(0.9)
	if version != _version:
		return
	# Devorado: a oscuras se acaba lo que faltara y los restos se quedan donde están.
	await _combat.devouring.release()
	if version != _version:
		return
	_player.equipment.clear_visuals()
	_combat.hurt.last_attacker = null
	var target := destination()
	_player.input_enabled = false
	_player.global_transform = target
	_player.velocity = Vector3.ZERO
	_player.movement.velocity = Vector3.ZERO
	_player.movement.gravity_velocity = 0.0
	_player.movement.is_falling = false
	_player.movement.is_jumping = false
	_player.reset_physics_interpolation()
	_player.health_component.revive()
	make_whole()
	_calm_hostiles()
	_combat.hud.hide_death()
	_player.update_nearest_planet()
	if _player.planet:
		_player.gravity_direction = _player.planet.get_gravity_direction(_player.global_position)
		_player.up_direction = -_player.gravity_direction
	# Como al activar al jugador: esperar a que el suelo de destino tenga colisión.
	var confirmations := 0
	var waited := 0.0
	while confirmations < 3 and waited < 15.0:
		await _combat.get_tree().create_timer(0.1).timeout
		if version != _version:
			return
		waited += 0.1
		confirmations = confirmations + 1 if _player.is_ground_ready() else 0
	_combat.set_state(PlayerCombat.State.IDLE)
	_combat.offhand.refresh()
	_player.input_enabled = true
	running = false
	await _combat.hud.fade_from_black(1.2)


## Deja lo que hubiera a medias: al cargar otra partida.
func cancel() -> void:
	_version += 1
	running = false


## El cuerpo entero, en pie y descansado. La vida la pone quien llama.
func make_whole() -> void:
	_combat.channels.stop("full")
	_combat.channels.stop("upper")
	_combat.stamina.refill()
	_combat.body_damage.restore()
	_combat.status.restore()
	if _player.needs != null:
		_player.needs.refill()
	_combat.hurtbox.set_enabled(true)
	_combat.body.stand_up()


## Dónde reaparecería ahora.
func destination() -> Transform3D:
	var bed := Bedroll.find_by_id(_combat.get_tree(), bed_id)
	if bed != null:
		return bed.respawn_transform()
	if _start == null:
		return _player.global_transform
	var fo := _floating_origin()
	return Transform3D(_start_basis, fo.from_canonical(_start) if fo != null else _start)


func _floating_origin() -> FloatingOrigin:
	return _combat.get_tree().get_first_node_in_group("floating_origin_manager") as FloatingOrigin


## Dónde está el jugador, en coordenadas que no se mueven con el origen flotante.
func _canonical_position() -> Vector3:
	var fo := _floating_origin()
	return fo.to_canonical(_player.global_position) if fo != null else _player.global_position


## Para la partida guardada: el lecho y dónde empezó.
func get_data() -> Dictionary:
	var data := {"bed_id": bed_id}
	if _start != null:
		data["start"] = DroppedItem.VisualState.encode(Transform3D(_start_basis, _start))
	return data


func restore_data(data: Dictionary) -> void:
	bed_id = str(data.get("bed_id", ""))
	var start: Variant = DroppedItem.VisualState.decode(data.start) if data.has("start") else null
	# Partidas antiguas: la posición cargada es el único punto de inicio conocido.
	_start = start.origin if start is Transform3D else _canonical_position()
	_start_basis = start.basis if start is Transform3D else _player.global_basis.orthonormalized()


## Guarda dónde empezó a jugar, para reaparecer ahí cuando no quede un lecho válido.
func record_start() -> void:
	if _start != null or not _player.input_enabled or not _player.is_on_floor():
		return
	_start = _canonical_position()
	_start_basis = _player.global_basis.orthonormalized()


## Las criaturas que venían a por él se olvidan y vuelven a lo suyo, curadas.
func _calm_hostiles() -> void:
	for node in _combat.get_tree().get_nodes_in_group("npc"):
		var npc := node as NPCController
		if npc == null or npc.is_dead or npc.ai_controller == null:
			continue
		if npc.ai_controller.target != _player:
			continue
		npc.ai_controller.target = null
		if npc.perception:
			npc.perception.forget()
		npc.ai_controller.transition_to(npc.initial_ai_state)
		if npc.health_component and not npc.health_component.is_dead:
			npc.health_component.revive()
