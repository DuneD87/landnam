class_name CombatInput
extends CombatPart

## Los botones del combate: qué pide cada uno, si ahora se puede y, si no, cuánto se guarda la pulsación
## hasta que se pueda.

## Cuánto tiempo sirve una pulsación guardada (golpe o esquiva) mientras otra acción termina.
const BUFFER_TIME := 0.45
## Clic izquierdo: soltado antes de esto es un golpe ligero; mantenido hasta aquí, el pesado.
const HOLD_TO_HEAVY := 0.18

## Lo pedido que aún no ha podido salir: &"light", &"heavy", &"dodge", &"guard" o &"" (nada).
var buffered: StringName = &""
## Clic izquierdo pulsado y aún sin decidir si es ligero o pesado (HOLD_TO_HEAVY).
var _press_pending: bool = false
var _press_time: float = 0.0
var _age: float = 0.0


## Devuelve true si el evento es del combate (y ya no debe hacer otra cosa).
func handle(event: InputEvent) -> bool:
	if _combat.state == PlayerCombat.State.DEAD or _combat.respawn.running:
		return event is InputEventMouseButton or event.is_action("dodge") or event.is_action("lock_on")
	if _player.inventory_ui.visible or _player.building_system.build_mode:
		return false
	if _player.climb != null and _player.climb.is_active():
		return false
	if event.is_action_pressed("lock_on"):
		if _combat.lock_target != null:
			_combat.release_lock()
		else:
			_combat.lock_on()
		return true
	if event.is_action_pressed("dodge"):
		request(&"dodge")
		return true
	# Clic derecho: guardia, si hay con qué (escudo con un arma de una mano, o arma a dos manos).
	if event.is_action("attack_2") and _combat.guarding.item() != null:
		if event.is_action_pressed("attack_2"):
			_combat.guarding.held = true
			request(&"guard")
		elif event.is_action_released("attack_2"):
			_combat.guarding.held = false
		return true
	var data := _combat.weapon()
	if data == null:
		return false
	if data.is_ranged():
		return _ranged_input(event, data)
	if not data.is_melee():
		return false
	var is_tool := data.category == ItemData.Category.TOOL
	if event.is_action_pressed("attack_1"):
		# El hacha, el pico y la azada talan, pican y allanan con su golpe de verdad (PlayerHarvest.strike).
		if is_tool and not enemy_near() and not TreeFelling.fells(data) and not RockMining.mines(data) \
				and not TerrainLeveling.levels(data):
			return false
		# Toque: golpe ligero al soltar; mantener: el pesado, que se carga (update_press).
		_press_pending = true
		_press_time = 0.0
		return true
	if event.is_action_released("attack_1"):
		if _press_pending:
			_press_pending = false
			request(&"light")
			return true
		return _combat.state == PlayerCombat.State.ATTACK and _combat.strikes.heavy
	return false


func _ranged_input(event: InputEvent, data: ItemData) -> bool:
	var ranged := _combat.ranged
	if event.is_action_pressed("attack_2"):
		ranged.aim_held = true
		ranged.enter()
		return true
	if event.is_action_released("attack_2"):
		ranged.aim_held = false
		return true
	if event.is_action_pressed("attack_1"):
		# La lanza sin apuntar pica cuerpo a cuerpo; apuntando, se carga el lanzamiento.
		if data.throwable and not ranged.aim_held:
			request(&"light")
			return true
		ranged.draw_held = true
		ranged.enter()
		return true
	if event.is_action_released("attack_1"):
		ranged.draw_held = false
		return true
	return false


## Olvida lo pulsado y lo que se mantenía, y baja la guardia.
func forget() -> void:
	_press_pending = false
	buffered = &""
	_combat.guarding.held = false


## La pulsación guardada envejece y caduca. Durante un golpe no: sale en cuanto el golpe acaba. Y un
## contraataque pedido al oír la esquiva espera hasta que los pies vuelven al suelo.
func advance(delta: float) -> void:
	var countering := _combat.state == PlayerCombat.State.DODGE and _combat.dodge.perfect and buffered in [&"light", &"heavy"]
	if _combat.state != PlayerCombat.State.ATTACK and not countering:
		_age += delta
	if _age > BUFFER_TIME:
		buffered = &""


## Hay algo a lo que pegar delante: con otra herramienta en la mano (una antorcha), el clic sigue
## siendo suyo salvo que haya un enemigo encima.
func enemy_near() -> bool:
	if _combat.lock_target != null:
		return true
	var forward := _combat.camera_forward()
	for node in _combat.get_tree().get_nodes_in_group("npc"):
		var npc := node as NPCController
		if npc == null or not npc.active or npc.is_dead:
			continue
		var to := npc.global_position - _player.global_position
		if to.length() < 3.6 and to.normalized().dot(forward) > 0.2:
			return true
	return false


## Pide [action]: sale ya si se puede; si no, se guarda.
func request(action: StringName) -> void:
	buffered = action
	_age = 0.0
	try_buffered()


## Ejecuta la acción guardada si el estado actual la admite ya.
func try_buffered() -> void:
	if buffered == &"":
		return
	match buffered:
		&"dodge":
			if can_dodge():
				buffered = &""
				_combat.dodge.start()
		&"light", &"heavy":
			if can_attack():
				var heavy := buffered == &"heavy"
				buffered = &""
				_combat.strikes.start(heavy)
		&"guard":
			if _combat.guarding.can_raise():
				buffered = &""
				_combat.guarding.start()


## Un golpe no se corta ni con otro golpe ni con una esquiva: lo pulsado espera a que acabe
## (PlayerStrikes._finish) y sale entonces.
func can_dodge() -> bool:
	if _combat.cripple.active() or _combat.status.blocks(&"dodge"):
		return false
	if _player.movement.is_swimming or _player.movement.is_falling or _player.movement.is_jumping:
		return false
	match _combat.state:
		PlayerCombat.State.IDLE, PlayerCombat.State.AIM:
			return true
		PlayerCombat.State.DODGE:
			return _combat.state_time >= _combat.dodge.total_time() * 0.82
	return false


func can_attack() -> bool:
	if _combat.cripple.active() or _combat.status.blocks(&"attack"):
		return false
	if _player.movement.is_swimming or _player.movement.is_falling or _combat.weapon() == null:
		return false
	match _combat.state:
		PlayerCombat.State.IDLE:
			return true
		PlayerCombat.State.GUARD:
			return _combat.counter.left > 0.0 and not _combat.counter.after_dodge
		PlayerCombat.State.DODGE:
			return _combat.state_time >= _combat.dodge.total_time() * 0.9
	return false


## Clic izquierdo mantenido: al pasar HOLD_TO_HEAVY sin soltar sale el pesado (que se sigue
## cargando mientras se mantenga); si se suelta antes, el ligero.
func update_press(delta: float) -> void:
	if not _press_pending:
		return
	if not Input.is_action_pressed("attack_1"):
		_press_pending = false
		request(&"light")
		return
	_press_time += delta
	if _press_time >= HOLD_TO_HEAVY:
		_press_pending = false
		request(&"heavy")
